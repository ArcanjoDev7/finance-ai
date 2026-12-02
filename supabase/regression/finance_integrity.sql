begin;

do $test$
declare
  owner_id uuid := gen_random_uuid();
  request_id uuid := gen_random_uuid();
  manual_id uuid := gen_random_uuid();
  action public.ai_actions;
  replay jsonb;
  items jsonb;
  manual_item jsonb;
  moved_id uuid;
  archived_account uuid;
  historical_conversion uuid;
begin
  insert into auth.users(id) values(owner_id);
  action := public.reserve_finance_chat(owner_id,request_id,'Teste de lançamento');
  assert (public.reserve_finance_chat(owner_id,request_id,'Teste de lançamento')).id = action.id;
  assert (select count(*) from public.chat_messages where user_id=owner_id) = 1;

  items := '[
    {"intent":"create_expense","transaction_type":"expense","amount_minor":5000,"occurred_at":"2026-10-20T15:00:00Z","description":"Mercado","metadata":{}},
    {"intent":"create_expense","transaction_type":"expense","amount_minor":0,"occurred_at":"2026-10-20T15:00:00Z","description":"Farmácia","metadata":{}}
  ]';
  begin
    perform public.save_finance_batch(owner_id,request_id,items,action.id);
    raise exception 'a bad second movement must fail the entire batch';
  exception when check_violation then
    null;
  end;
  assert (select count(*) from public.transactions where user_id=owner_id) = 0;
  assert (select status::text from public.ai_actions where id=action.id) = 'received';

  items := jsonb_set(items,'{1,amount_minor}','2000');
  replay := public.save_finance_batch(owner_id,request_id,items,action.id);
  assert (select count(*) from public.transactions where user_id=owner_id) = 2;
  assert public.save_finance_batch(owner_id,request_id,items,action.id) = replay;
  assert (select count(*) from public.transactions where user_id=owner_id) = 2;
  assert (select count(*) from public.chat_messages where user_id=owner_id) = 2;

  manual_item := '[{"intent":"create_income","transaction_type":"income","amount_minor":10000,
    "occurred_at":"2026-11-10T15:00:00Z","description":"Receita manual","metadata":{}}]';
  replay := public.save_finance_batch(owner_id,manual_id,manual_item);
  assert public.save_finance_batch(owner_id,manual_id,manual_item) = replay;
  assert (select count(*) from public.transactions where user_id=owner_id) = 3;

  select id into moved_id from public.transactions where user_id=owner_id and idempotency_key=request_id;
  update public.transactions set occurred_at='2026-11-10T15:00:00Z' where id=moved_id;
  assert (select expense_minor from public.monthly_reports
    where user_id=owner_id and currency_code='BRL' and reference_month='2026-10-01') = 2000;
  assert (select expense_minor from public.monthly_reports
    where user_id=owner_id and currency_code='BRL' and reference_month='2026-11-01') = 5000;

  perform public.save_finance_batch(owner_id,gen_random_uuid(),
    '[{"intent":"create_expense","transaction_type":"expense","currency":"USD","amount_minor":9000,
       "occurred_at":"2026-11-10T15:00:00Z","description":"USD","metadata":{}}]');
  assert (select expense_minor from public.monthly_reports
    where user_id=owner_id and currency_code='USD' and reference_month='2026-11-01') = 9000;
  assert (select expense_minor from public.monthly_summary(owner_id,'2026-11-01')) = 5000;

  select t.account_id into archived_account from public.transactions t
    where t.id=moved_id;
  insert into public.transactions(user_id,wallet_id,account_id,amount_minor,
    transaction_type,occurred_at,metadata)
  select owner_id,t.wallet_id,archived_account,1500,'crypto_sell',t.occurred_at,
    '{"intent":"create_crypto_conversion","investment":"Bitcoin"}'::jsonb
  from public.transactions t where t.id=moved_id returning id into historical_conversion;
  update public.accounts set deleted_at=now() where id=archived_account;
  update public.transactions set transaction_type='crypto_conversion' where id=historical_conversion;
  assert (select transaction_type::text from public.transactions where id=historical_conversion) = 'crypto_conversion';

  assert not has_function_privilege('authenticated',
    'public.save_finance_batch(uuid,uuid,jsonb,uuid,text)','execute');
  assert not has_function_privilege('anon',
    'public.reserve_finance_chat(uuid,uuid,text,uuid)','execute');
end;
$test$;

rollback;
