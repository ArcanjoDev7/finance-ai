-- Keep finance writes and projections consistent when a request is retried.
create or replace function public.calculate_balance(p_account_id uuid)
returns bigint language sql stable security invoker set search_path = public as $$
  select a.opening_balance_minor + coalesce(sum(
    case when t.account_id = a.id then case
      when t.metadata->>'intent' = 'create_crypto_conversion' then 0
      when t.transaction_type in ('income','refund','crypto_sell') then t.amount_minor
      when t.transaction_type in ('expense','investment','crypto_buy','transfer') then -t.amount_minor
      else 0 end
    when t.destination_account_id = a.id and t.transaction_type = 'transfer' then t.amount_minor
    else 0 end
  ), 0)
  from public.accounts a
  left join public.transactions t on (t.account_id = a.id or t.destination_account_id = a.id)
    and t.status = 'paid' and t.deleted_at is null and t.currency_code = a.currency_code
  where a.id = p_account_id and a.deleted_at is null
  group by a.opening_balance_minor;
$$;

create or replace function public.init_account_balance()
returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.current_balance_minor := new.opening_balance_minor;
  elsif old.opening_balance_minor <> new.opening_balance_minor then
    new.current_balance_minor := old.current_balance_minor + new.opening_balance_minor - old.opening_balance_minor;
  end if;
  return new;
end;
$$;

create trigger accounts_init_balance
before insert or update of opening_balance_minor on public.accounts
for each row execute function public.init_account_balance();

create or replace function public.refresh_finance_month(p_user uuid, p_month date, p_currency char(3))
returns void language sql set search_path = public as $$
  insert into public.monthly_reports(user_id,reference_month,currency_code,income_minor,expense_minor,investment_minor,profit_minor,net_worth_minor,calculated_at)
  select p_user,p_month,p_currency, totals.income,totals.expense,totals.invested,
    totals.income-totals.expense-totals.invested,
    coalesce((select sum(current_balance_minor) from public.accounts where user_id=p_user and currency_code=p_currency and deleted_at is null),0)
      + coalesce((select sum(current_amount_minor) from public.investments i join public.accounts a on a.id=i.account_id where i.user_id=p_user and a.currency_code=p_currency and i.deleted_at is null),0),
    now()
  from (
    select coalesce(sum(amount_minor) filter(where transaction_type in ('income','refund','crypto_sell')),0) income,
      coalesce(sum(amount_minor) filter(where transaction_type = 'expense'),0) expense,
      coalesce(sum(amount_minor) filter(where transaction_type in ('investment','crypto_buy')),0) invested
    from public.transactions
    where user_id=p_user and currency_code=p_currency and status='paid' and deleted_at is null
      and metadata->>'intent' is distinct from 'create_crypto_conversion'
      and occurred_at >= p_month::timestamp at time zone 'America/Sao_Paulo'
      and occurred_at < (p_month + interval '1 month') at time zone 'America/Sao_Paulo'
  ) totals
  on conflict(user_id,reference_month,currency_code) do update
  set income_minor=excluded.income_minor, expense_minor=excluded.expense_minor,
      investment_minor=excluded.investment_minor, profit_minor=excluded.profit_minor,
      net_worth_minor=excluded.net_worth_minor, calculated_at=excluded.calculated_at;
$$;

revoke execute on function public.refresh_finance_month(uuid,date,char) from public, anon, authenticated;

create or replace function public.refresh_transaction_projections()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  affected record;
  old_month date;
  new_month date;
begin
  if tg_op <> 'INSERT' then
    old_month := date_trunc('month', old.occurred_at at time zone 'America/Sao_Paulo')::date;
  end if;
  if tg_op <> 'DELETE' then
    new_month := date_trunc('month', new.occurred_at at time zone 'America/Sao_Paulo')::date;
  end if;
  update public.accounts a
  set current_balance_minor=coalesce(public.calculate_balance(a.id),0)
  where a.deleted_at is null and a.id in (old.account_id,old.destination_account_id,new.account_id,new.destination_account_id);

  for affected in
    select old.user_id as owner, old_month as month, old.currency_code as currency where old_month is not null
    union
    select new.user_id, new_month, new.currency_code where new_month is not null
  loop
    update public.budgets b set used_amount_minor=coalesce((
      select sum(t.amount_minor)
      from public.transactions t
      join public.profiles p on p.user_id=t.user_id and p.default_currency=t.currency_code
      where t.user_id=b.user_id and t.category_id=b.category_id and t.transaction_type='expense'
        and t.status='paid' and t.deleted_at is null
        and t.occurred_at >= b.reference_month::timestamp at time zone 'America/Sao_Paulo'
        and t.occurred_at < (b.reference_month + interval '1 month') at time zone 'America/Sao_Paulo'
    ),0) where b.user_id=affected.owner and b.reference_month=affected.month;
    perform public.refresh_finance_month(affected.owner,affected.month,affected.currency);
  end loop;
  return coalesce(new,old);
end;
$$;

-- Existing reports may already contain amounts left in the original period.
update public.accounts set current_balance_minor=coalesce(public.calculate_balance(id),0) where deleted_at is null;

do $$
declare period record;
begin
  for period in
    select user_id as owner, reference_month as month, currency_code as currency from public.monthly_reports
    union
    select user_id, date_trunc('month', occurred_at at time zone 'America/Sao_Paulo')::date, currency_code
    from public.transactions where deleted_at is null
  loop
    perform public.refresh_finance_month(period.owner,period.month,period.currency);
  end loop;
end;
$$;

create or replace function public.save_finance_batch(
  p_user uuid, p_key uuid, p_items jsonb, p_chat_action uuid default null,
  p_model text default null
)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  chat_action public.ai_actions%rowtype;
  item jsonb;
  result_items jsonb := '[]'::jsonb;
  result jsonb;
  saved_id uuid;
  selected_wallet uuid;
  selected_account uuid;
  entry_key uuid;
  entry_currency char(3);
  position integer := 0;
begin
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 10 then
    raise exception 'invalid number of finance actions';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
  if p_chat_action is not null then
    select * into strict chat_action from public.ai_actions where id=p_chat_action and user_id=p_user and idempotency_key=p_key for update;
    if chat_action.status='processed' then
      return chat_action.result_json;
    end if;
  end if;

  for item in select value from jsonb_array_elements(p_items)
  loop
    if item ? 'transaction_type' then
      entry_currency := coalesce(item->>'currency','BRL');
      selected_wallet := null;
      selected_account := null;
      select w.id into selected_wallet from public.wallets w
      where w.user_id=p_user and w.currency_code=entry_currency and not w.is_archived and w.deleted_at is null
      order by w.created_at,w.id limit 1;
      if selected_wallet is null then
        insert into public.wallets(user_id,name,currency_code)
        values(p_user,'Carteira principal (' || trim(entry_currency) || ') · ' || substr(gen_random_uuid()::text,1,8),entry_currency)
        returning id into selected_wallet;
      end if;
      select a.id into selected_account from public.accounts a
      where a.user_id=p_user and a.wallet_id=selected_wallet and a.currency_code=entry_currency and a.deleted_at is null
      order by (a.name <> 'Conta principal'),a.created_at,a.id limit 1;
      if selected_account is null then
        insert into public.accounts(user_id,wallet_id,name,account_type,currency_code)
        values(p_user,selected_wallet,'Conta principal · ' || substr(gen_random_uuid()::text,1,8),'checking',entry_currency)
        returning id into selected_account;
      end if;

      entry_key := case when position=0 then p_key else md5(p_key::text || ':' || position)::uuid end;
      insert into public.transactions(user_id,wallet_id,account_id,amount_minor,currency_code,description,
        transaction_type,payment_method,occurred_at,idempotency_key,metadata)
      values(p_user,selected_wallet,selected_account,(item->>'amount_minor')::bigint,entry_currency,
        item->>'description',(item->>'transaction_type')::public.transaction_type,
        case when item->>'account'='Cartão' then 'credit_card'::public.payment_method end,
        (item->>'occurred_at')::timestamptz,entry_key,item->'metadata')
      on conflict(user_id,idempotency_key) do nothing returning id into saved_id;
      if saved_id is null then
        select t.id into strict saved_id from public.transactions t where t.user_id=p_user and t.idempotency_key=entry_key;
      end if;
      item := item - 'transaction_type' - 'amount_minor' - 'metadata'
        || jsonb_build_object('savedTransactionId',saved_id);
    end if;
    result_items := result_items || jsonb_build_array(item);
    position := position + 1;
  end loop;

  result := case when position=1 then result_items->0
    else jsonb_build_object('intent','multiple_actions','actions',result_items)
  end;
  if p_chat_action is not null then
    insert into public.chat_messages(user_id,chat_session_id,role,content,model_name)
    values(p_user,chat_action.chat_session_id,'assistant',result,p_model);
    update public.ai_actions set intent=result->>'intent',result_json=result,status='processed',processed_at=now()
    where id=p_chat_action;
    update public.chat_sessions set last_message_at=now() where id=chat_action.chat_session_id;
  end if;
  return result;
end;
$$;

revoke execute on function public.save_finance_batch(uuid,uuid,jsonb,uuid,text) from public, anon, authenticated;
grant execute on function public.save_finance_batch(uuid,uuid,jsonb,uuid,text) to service_role;


-- Reserve one user message for each request key, including safe retries.
create or replace function public.reserve_finance_chat(
  p_user uuid, p_key uuid, p_message text, p_session uuid default null
)
returns public.ai_actions language plpgsql security invoker set search_path = public as $$
declare
  existing_action public.ai_actions;
  session_id uuid := p_session;
  user_message_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
  select * into existing_action from public.ai_actions
    where user_id=p_user and idempotency_key=p_key;
  if found then
    if existing_action.input_json->>'message' is distinct from p_message then
      raise exception 'idempotency key already used' using errcode='22023';
    end if;
    return existing_action;
  end if;
  if session_id is null then
    insert into public.chat_sessions(user_id,title)
    values(p_user,left(p_message,80)) returning id into session_id;
  elsif not exists(select 1 from public.chat_sessions
    where id=session_id and user_id=p_user and deleted_at is null) then
    raise exception 'chat session not found' using errcode='P0002';
  end if;

  insert into public.chat_messages(user_id,chat_session_id,role,content)
  values(p_user,session_id,'user',jsonb_build_object('text',p_message)) returning id into user_message_id;
  insert into public.ai_actions(user_id,chat_session_id,message_id,intent,input_json,idempotency_key,status)
  values(p_user,session_id,user_message_id,'pending',jsonb_build_object('message',p_message),p_key,'received')
  returning * into existing_action;
  return existing_action;
end;
$$;
revoke execute on function public.reserve_finance_chat(uuid,uuid,text,uuid) from public, anon, authenticated;
grant execute on function public.reserve_finance_chat(uuid,uuid,text,uuid) to service_role;


-- Revalidate ownership when a relationship is assigned. Historical movements
-- can still have a date, type, or deletion timestamp updated after archival.
drop trigger transactions_assert_ownership on public.transactions;
create trigger transactions_assert_ownership
before insert or update of user_id,wallet_id,account_id,destination_account_id,category_id
on public.transactions for each row execute function public.assert_transaction_ownership();

-- Give conversions their own ledger type. Older rows carry the intent in
-- metadata and can be reclassified even when the destination was not stored.
update public.transactions
set transaction_type='crypto_conversion'
where transaction_type='crypto_sell' and metadata->>'intent'='create_crypto_conversion';

create or replace function public.monthly_summary(p_user_id uuid,p_month date)
returns table(income_minor bigint,expense_minor bigint,investment_minor bigint,net_minor bigint)
language sql stable security invoker set search_path = public as $$
  select coalesce(sum(t.amount_minor) filter(where transaction_type in ('income','refund','crypto_sell')),0),
    coalesce(sum(t.amount_minor) filter(where transaction_type='expense'),0),
    coalesce(sum(t.amount_minor) filter(where transaction_type in ('investment','crypto_buy')),0),
    coalesce(sum(case when transaction_type in ('income','refund','crypto_sell') then t.amount_minor
      when transaction_type in ('expense','investment','crypto_buy') then -t.amount_minor else 0 end),0)
  from public.transactions t join public.profiles p on p.user_id=t.user_id and p.default_currency=t.currency_code
  where t.user_id=p_user_id and t.status='paid' and t.deleted_at is null
    and t.occurred_at >= date_trunc('month',p_month)::timestamp at time zone 'America/Sao_Paulo'
    and t.occurred_at < (date_trunc('month',p_month)::timestamp + interval '1 month') at time zone 'America/Sao_Paulo';
$$;

create or replace function public.year_summary(p_user_id uuid,p_year int)
returns table(income_minor bigint,expense_minor bigint,investment_minor bigint,net_minor bigint)
language sql stable security invoker set search_path = public as $$
  select coalesce(sum(t.amount_minor) filter(where transaction_type in ('income','refund','crypto_sell')),0),
    coalesce(sum(t.amount_minor) filter(where transaction_type='expense'),0),
    coalesce(sum(t.amount_minor) filter(where transaction_type in ('investment','crypto_buy')),0),
    coalesce(sum(case when transaction_type in ('income','refund','crypto_sell') then t.amount_minor
      when transaction_type in ('expense','investment','crypto_buy') then -t.amount_minor else 0 end),0)
  from public.transactions t join public.profiles p on p.user_id=t.user_id and p.default_currency=t.currency_code
  where t.user_id=p_user_id and t.status='paid' and t.deleted_at is null
    and t.occurred_at >= make_date(p_year,1,1)::timestamp at time zone 'America/Sao_Paulo'
    and t.occurred_at < make_date(p_year+1,1,1)::timestamp at time zone 'America/Sao_Paulo';
$$;


alter table public.profiles add column card_closing_day smallint not null default 31
  check (card_closing_day between 1 and 31);

create or replace function public.reset_finance_ledger(p_user uuid)
returns void language plpgsql security invoker set search_path = public as $$
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
  update public.transactions set deleted_at=now() where user_id=p_user and deleted_at is null;
  update public.accounts set opening_balance_minor=0
    where user_id=p_user and deleted_at is null and opening_balance_minor<>0;
end;
$$;
revoke execute on function public.reset_finance_ledger(uuid) from public, anon, authenticated;
grant execute on function public.reset_finance_ledger(uuid) to service_role;
