import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  canonicalCryptoAsset,
  clarification,
  directCommands,
  explicitOccurredDate,
  fetchPages,
  type FinanceAction,
  isNonStatement,
  type LedgerRow,
  ledgerTotals,
  monthBounds,
  normalizeText,
  parseBrlAmount,
  parseFinanceAction,
  parseModelPayload,
  transactionTypeFor,
} from "./finance.ts";

const connectFinanceDatabase = (url: string, key: string) =>
  createClient(url, key);
type FinanceDatabase = ReturnType<typeof connectFinanceDatabase>;
type ReservedChatAction = {
  id: string;
  chat_session_id: string;
  message_id: string | null;
  status: string;
  result_json: unknown;
};

type ChatRequest = {
  message?: unknown;
  sessionId?: unknown;
  idempotencyKey?: unknown;
  operation?: unknown;
  manualAction?: unknown;
};

const jsonHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-request-id",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
};

function response(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: jsonHeaders });
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
      .test(value);
}

function formatBrlMinor(value: number) {
  const sign = value < 0 ? "-" : "";
  const [integer, decimal] = Math.abs(Math.round(value)).toString().padStart(
    3,
    "0",
  ).replace(/(\d{2})$/, ".$1").split(".");
  return `${sign}R$ ${
    integer.replace(/\B(?=(\d{3})+(?!\d))/g, ".")
  },${decimal}`;
}

function paidLedger(admin: FinanceDatabase, userId: string) {
  return admin.from("transactions").select(
    "id,amount_minor,transaction_type,metadata",
  )
    .eq("user_id", userId).eq("currency_code", "BRL").eq("status", "paid").is(
      "deleted_at",
      null,
    );
}

async function directQuery(
  admin: FinanceDatabase,
  userId: string,
  message: string,
): Promise<FinanceAction | null> {
  const text = normalizeText(message);
  if (
    !/\b(quanto|qual|quais|mostre|ver|resumo|saldo|patrimonio)\b/.test(text)
  ) return null;
  const monthlyExpenses =
    /\b(gastei|gasto|gastos|despesa|despesas)\b/.test(text) &&
    /\b(mes|mensal)\b/.test(text);
  const asset = canonicalCryptoAsset(message);
  const cryptoQuery = Boolean(
    asset || /\b(cripto|criptomoeda|criptomoedas|criptoativos)\b/.test(text),
  ) && /\b(tenho|possuo|saldo|quanto)\b/.test(text);
  const investmentsQuery =
    /\b(investido|investimento|investimentos|cdb|lci|lca|tesouro|acoes|etf|fii)\b/
      .test(text);
  const summary = /\b(saldo|patrimonio|resumo)\b/.test(text) ||
    /\bquanto\b.*\btenho\b/.test(text);
  if (!monthlyExpenses && !cryptoQuery && !investmentsQuery && !summary) {
    return null;
  }

  const previousMonth = /\b(mes (?:passado|anterior)|ultimo mes)\b/.test(text);
  const [monthFrom, monthTo] = monthBounds(new Date(), previousMonth ? -1 : 0);
  const rows = await fetchPages<LedgerRow>((after, size) => {
    // Rebuild the query per page: PostgREST builders are mutable.
    let query = paidLedger(admin, userId);
    if (monthlyExpenses) {
      query = query.eq("transaction_type", "expense").gte(
        "occurred_at",
        monthFrom.toISOString(),
      ).lt("occurred_at", monthTo.toISOString());
    } else if (cryptoQuery) {
      query = query.in("transaction_type", [
        "crypto_buy",
        "crypto_sell",
        "crypto_conversion",
      ]);
    } else if (investmentsQuery) {
      query = query.eq("transaction_type", "investment");
    }
    if (after) query = query.gt("id", after);
    return query.order("id").limit(size);
  });

  if (monthlyExpenses) {
    const total = rows.reduce((sum, row) => sum + Number(row.amount_minor), 0);
    const period = previousMonth ? "No mês passado" : "Neste mês";
    return {
      intent: "query_month_expenses",
      amount: total / 100,
      answer: period + ", suas despesas registradas somam " +
        formatBrlMinor(total) + ".",
      confidence: 1,
    };
  }

  const openings = summary && !cryptoQuery && !investmentsQuery
    ? await fetchPages<{ id: string; opening_balance_minor: number | string }>(
      (after, size) => {
        let query = admin.from("accounts").select("id,opening_balance_minor")
          .eq("user_id", userId).eq("currency_code", "BRL").is(
            "deleted_at",
            null,
          );
        if (after) query = query.gt("id", after);
        return query.order("id").limit(size);
      },
    )
    : [];
  const totals = ledgerTotals(
    rows,
    openings.reduce((sum, row) => sum + Number(row.opening_balance_minor), 0),
  );
  if (cryptoQuery) {
    const amount = asset
      ? totals.crypto.get(asset) ?? 0
      : [...totals.crypto.values()].reduce((sum, value) => sum + value, 0);
    return {
      intent: "query_crypto_position",
      amount: amount / 100,
      answer: "A movimentação líquida registrada em " +
        (asset ?? "criptoativos") + " é " + formatBrlMinor(amount) +
        " em BRL. A cotação de mercado não está conectada.",
      confidence: 1,
    };
  }
  if (investmentsQuery) {
    return {
      intent: "query_investments",
      amount: totals.investments / 100,
      answer: "Você tem " + formatBrlMinor(totals.investments) +
        " em aportes registrados em BRL.",
      confidence: 1,
    };
  }
  return {
    intent: "query_summary",
    amount: totals.netWorth / 100,
    answer: "Saldo disponível: " + formatBrlMinor(totals.cash) +
      ". Patrimônio registrado em BRL: " + formatBrlMinor(totals.netWorth) +
      ".",
    confidence: 1,
  };
}

function financeBatchItems(
  actions: FinanceAction[],
  source: string,
  explicitInstant?: string,
) {
  const now = new Date();
  return actions.map((action) => {
    const type = transactionTypeFor(action.intent);
    if (!type || !action.amount) return action;
    const occurredAt = explicitInstant ??
      (action.date ? action.date + "T12:00:00-03:00" : now.toISOString());
    return {
      ...action,
      currency: "BRL",
      description: action.description || action.investment || action.intent,
      transaction_type: type,
      amount_minor: Math.round(action.amount * 100),
      occurred_at: occurredAt,
      metadata: {
        source,
        intent: action.intent,
        category: action.category,
        investment: action.investment,
        destinationInvestment: action.destinationInvestment,
        quantity: action.quantity,
        account: action.account,
        bank: action.bank,
        wallet: action.wallet,
        investmentType: action.investmentType,
        yieldDescription: action.yieldDescription,
      },
    };
  });
}

function validateAction(action: FinanceAction) {
  if (!transactionTypeFor(action.intent)) return action;
  if (!action.amount || action.confidence < 0.65) {
    return clarification("Informe a movimentação e o valor exato em reais.");
  }
  if (action.currency && action.currency !== "BRL") {
    return clarification("Informe o valor da movimentação em reais (BRL).");
  }
  if (
    action.intent === "create_crypto_conversion" &&
    (!action.investment || !action.destinationInvestment ||
      action.investment.toUpperCase() ===
        action.destinationInvestment.toUpperCase())
  ) {
    return clarification("Informe dois ativos diferentes para a conversão.");
  }
  if (
    (action.intent === "create_crypto_purchase" ||
      action.intent === "create_crypto_sale") && !action.investment
  ) {
    return clarification("Informe o ativo da operação.");
  }
  return action;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: jsonHeaders });
  }
  if (request.method !== "POST") {
    return response({ error: { code: "METHOD_NOT_ALLOWED" } }, 405);
  }
  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return response({ error: { code: "UNAUTHORIZED" } }, 401);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
    return response({ error: { code: "SERVICE_CONFIGURATION_REQUIRED" } }, 503);
  }

  let payload: ChatRequest;
  try {
    const raw: unknown = await request.json();
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
      throw new Error("not a request");
    }
    payload = raw as ChatRequest;
  } catch {
    return response({ error: { code: "INVALID_JSON" } }, 400);
  }
  if (!isUuid(payload.idempotencyKey)) {
    return response({ error: { code: "INVALID_IDEMPOTENCY_KEY" } }, 400);
  }
  if (payload.sessionId != null && !isUuid(payload.sessionId)) {
    return response({ error: { code: "INVALID_SESSION_ID" } }, 400);
  }
  if (
    payload.operation != null && payload.operation !== "reset_account" &&
    payload.operation !== "manual"
  ) {
    return response({ error: { code: "INVALID_OPERATION" } }, 400);
  }
  if (
    payload.operation !== "manual" &&
    (typeof payload.message !== "string" || !payload.message.trim() ||
      payload.message.length > 2_000)
  ) {
    return response({ error: { code: "INVALID_MESSAGE" } }, 400);
  }

  const userClient = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: authorization } },
  });
  const { data: userResult, error: userError } = await userClient.auth
    .getUser();
  if (userError || !userResult.user) {
    return response({ error: { code: "UNAUTHORIZED" } }, 401);
  }
  const userId = userResult.user.id;
  const admin = connectFinanceDatabase(supabaseUrl, serviceRoleKey);

  if (payload.operation === "reset_account") {
    const { error } = await admin.rpc("reset_finance_ledger", {
      p_user: userId,
    });
    if (error) {
      return response({ error: { code: "ACCOUNT_RESET_FAILED" } }, 500);
    }
    return response({
      action: { intent: "reset_account", confidence: 1 },
      replayed: false,
    });
  }
  if (payload.operation === "manual") {
    try {
      if (typeof payload.manualAction !== "object" || !payload.manualAction) {
        throw new Error("missing action");
      }
      const raw = payload.manualAction as Record<string, unknown>;
      const action = validateAction(
        parseFinanceAction({ ...raw, confidence: 1 }),
      );
      if (!transactionTypeFor(action.intent)) throw new Error("invalid action");
      const instant = typeof raw.occurred_at === "string"
        ? new Date(raw.occurred_at)
        : null;
      if (instant && !Number.isFinite(instant.valueOf())) {
        throw new Error("invalid date");
      }
      const { data, error } = await admin.rpc("save_finance_batch", {
        p_user: userId,
        p_key: payload.idempotencyKey,
        p_items: financeBatchItems([action], "manual", instant?.toISOString()),
      });
      if (error) {
        return response({ error: { code: "ACTION_PERSISTENCE_FAILED" } }, 500);
      }
      return response({ action: data });
    } catch {
      return response({ error: { code: "INVALID_ACTION" } }, 400);
    }
  }

  const message = payload.message as string;
  const { data: action, error: reserveError } = await admin.rpc(
    "reserve_finance_chat",
    {
      p_user: userId,
      p_key: payload.idempotencyKey,
      p_message: message,
      p_session: payload.sessionId ?? null,
    },
  ).single<ReservedChatAction>();
  if (reserveError || !action) {
    if (reserveError?.code === "P0002") {
      return response({ error: { code: "SESSION_NOT_FOUND" } }, 404);
    }
    if (reserveError?.code === "22023") {
      return response({ error: { code: "IDEMPOTENCY_CONFLICT" } }, 409);
    }
    return response({ error: { code: "ACTION_CREATION_FAILED" } }, 500);
  }
  const sessionId = action.chat_session_id;
  if (action.status === "processed") {
    return response({ sessionId, action: action.result_json, replayed: true });
  }

  const finish = async (actions: FinanceAction[], source: string) => {
    const verified = actions.map(validateAction);
    // Save all movements or ask for clarification before saving any of them.
    const uncertain = verified.find((item) =>
      item.intent === "needs_clarification"
    );
    const { data, error } = await admin.rpc("save_finance_batch", {
      p_user: userId,
      p_key: payload.idempotencyKey,
      p_items: financeBatchItems(uncertain ? [uncertain] : verified, source),
      p_chat_action: action.id,
      p_model: source,
    });
    if (error) {
      return response({ error: { code: "ACTION_PERSISTENCE_FAILED" } }, 500);
    }
    return response({ sessionId, action: data, replayed: false, source });
  };

  try {
    const databaseAnswer = await directQuery(admin, userId, message);
    if (databaseAnswer) return await finish([databaseAnswer], "database");
  } catch {
    return response({ error: { code: "QUERY_FAILED" } }, 500);
  }

  const direct = directCommands(message);
  if (direct) return await finish(direct, "deterministic-command-parser");

  const geminiKey = Deno.env.get("GEMINI_API_KEY");
  const configuredModel = Deno.env.get("GEMINI_MODEL");
  if (!geminiKey) {
    return response({ error: { code: "AI_CONFIGURATION_REQUIRED" } }, 503);
  }

  let historyQuery = admin.from("chat_messages")
    .select("role,content").eq("user_id", userId).eq(
      "chat_session_id",
      sessionId,
    ).is("deleted_at", null);
  if (action.message_id) {
    historyQuery = historyQuery.neq("id", action.message_id);
  }
  const { data: recentMessages, error: historyError } = await historyQuery
    .order("created_at", { ascending: false }).limit(8);
  if (historyError) return response({ error: { code: "QUERY_FAILED" } }, 500);
  const conversationHistory = (recentMessages ?? []).reverse().map((item) => {
    const content = item.content as Record<string, unknown> | null;
    const value = content?.text ?? content?.answer ?? content?.description ??
      content?.intent;
    return typeof value === "string" ? item.role + ": " + value : null;
  }).filter((item): item is string => item != null).join("\n");
  const instruction =
    `Você é o assistente financeiro do Finance AI para usuários brasileiros.
Responda exclusivamente com um objeto JSON válido, sem markdown ou texto fora do JSON.

Intents permitidos:
- create_expense: gasto, compra, pagamento ou conta que o usuário afirma que realizou.
- create_income: salário, venda, reembolso ou dinheiro que o usuário afirma que recebeu.
- create_investment: aporte em renda fixa, ações, ETF, FII, fundos ou previdência.
- create_crypto_purchase, create_crypto_sale ou create_crypto_conversion.
- reset_account: somente pedido explícito para zerar, limpar ou reiniciar a conta.
- financial_guidance: pergunta, explicação, comparação, planejamento ou orientação financeira geral.
- needs_clarification: falta informação essencial ou a frase é ambígua.

Regras:
1. Perguntas nunca criam lançamentos. Use financial_guidance e escreva a resposta em answer.
2. Para criar um lançamento, o fato deve estar concluído e o valor precisa ter sido informado. Se faltar valor, use needs_clarification e pergunte em answer.
3. Não transforme planos futuros, exemplos ou hipóteses em lançamentos.
4. Entenda linguagem informal, abreviações, erros de digitação e valores brasileiros como "1.250,90", "50 conto" e "2k".
5. Para cartão, use account="Cartão" apenas se houver menção explícita a cartão, crédito ou fatura; caso contrário use "Conta principal".
6. Responda em português claro. Em orientações, seja educativo, prudente e não prometa retornos. Se a pergunta exigir dados atuais não fornecidos, explique essa limitação.
7. Use o histórico apenas para resolver referências como "isso" ou "e ontem". Nunca reutilize silenciosamente um valor antigo em um novo lançamento.
8. Extraia quando aplicável: intent, amount numérico em reais, currency, category, description, date (YYYY-MM-DD), account, quantity, investment, bank, wallet, answer e confidence (0 a 1). Nunca invente valores.
9. Se a mensagem contiver duas ou mais movimentações, devolva {"actions":[...]} com uma ação separada para cada movimentação. Nunca some valores nem descarte uma delas.
10. "Guardar", "poupar", "separar para reserva" ou colocar dinheiro em cofrinho/caixinha é create_investment; use o nome do destino em investment.
11. Corrija erros de digitação evidentes em verbos financeiros, por exemplo "cmprei BNB" significa "comprei BNB". Nunca altere o valor informado.
12. Para criptomoedas, normalize investment para o ticker em maiúsculas quando reconhecido (BTC, ETH, BNB, SOL, ADA, DOGE, XRP, USDT, USDC, AVAX, DOT, LINK, LTC, TRX, TON ou SHIB).
13. Para ações, preserve o ticker em maiúsculas (por exemplo PETR4). Quando uma receita mencionar a instituição de origem, preencha bank com o nome normalizado do banco.

Formato para uma ação: {"intent":"...","amount":0,"description":"...","confidence":0.0}.
Formato para várias: {"actions":[{"intent":"..."},{"intent":"..."}]}.

Data atual do servidor: ${new Date().toISOString()}.
Histórico recente da mesma conta e conversa:
${conversationHistory || "(sem histórico)"}

Mensagem atual: ${message}`;
  const candidateModels = [
    ...new Set([
      configuredModel ?? "gemini-3.5-flash-lite",
      "gemini-3.1-flash-lite",
      "gemini-2.5-flash-lite",
    ]),
  ];
  let model = candidateModels[0];
  let geminiResponse: Response | undefined;
  for (const candidate of candidateModels) {
    const result = await fetch(
      `https://generativelanguage.googleapis.com/v1/models/${
        encodeURIComponent(candidate)
      }:generateContent`,
      {
        method: "POST",
        signal: AbortSignal.timeout(15_000),
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": geminiKey,
        },
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: instruction }] }],
          generationConfig: {
            responseMimeType: "application/json",
            maxOutputTokens: 700,
          },
        }),
      },
    ).catch(() => undefined);
    if (!result) continue;
    geminiResponse = result;
    model = candidate;
    if (
      result.ok ||
      (result.status !== 404 && result.status !== 429 && result.status !== 503)
    ) break;
  }
  if (!geminiResponse) {
    return response({ error: { code: "AI_PROVIDER_UNAVAILABLE" } }, 502);
  }
  if (!geminiResponse.ok) {
    const upstream = await geminiResponse.json().catch(() => null) as {
      error?: { status?: unknown; code?: unknown; message?: unknown };
    } | null;
    const providerCode = typeof upstream?.error?.status === "string"
      ? upstream.error.status
      : typeof upstream?.error?.code === "number"
      ? `HTTP_${upstream.error.code}`
      : "unknown_error";
    console.error("Gemini request rejected", {
      status: geminiResponse.status,
      providerCode,
    });
    const providerMessage = typeof upstream?.error?.message === "string"
      ? upstream.error.message.slice(0, 280)
      : undefined;
    return response({
      error: {
        code: "AI_PROVIDER_UNAVAILABLE",
        providerStatus: geminiResponse.status,
        providerCode,
        providerMessage,
        providerModels: candidateModels,
        provider: "gemini",
      },
    }, 502);
  }

  const modelResult = await geminiResponse.json().catch(() => null) as {
    candidates?: Array<{ content?: { parts?: Array<{ text?: string }> } }>;
  } | null;
  const modelText = modelResult?.candidates?.[0]?.content?.parts?.map((part) =>
    part.text ?? ""
  ).join("") ?? "";
  let parsedActions: FinanceAction[];
  try {
    parsedActions = parseModelPayload(modelText);
  } catch {
    return response({ error: { code: "INVALID_AI_RESPONSE" } }, 502);
  }

  // Write only completed movements with a value present in the user's message.
  // When a sentence cannot be matched to one amount and date, ask for a complete command.
  const hasWrite = parsedActions.some((item) =>
    transactionTypeFor(item.intent)
  );
  if (hasWrite) {
    const localAmount = parseBrlAmount(message);
    if (
      parsedActions.length !== 1 || isNonStatement(normalizeText(message)) ||
      !/\b(comprei|cmprei|adquiri|gastei|paguei|recebi|ganhei|depositaram|caiu|vendi|converti|troquei|investi|apliquei|guardei|separei|poupei|transferi)\b/
        .test(normalizeText(message)) ||
      localAmount == null || parsedActions[0].amount !== localAmount
    ) {
      return await finish([
        clarification(
          "Informe uma movimentação concluída por comando, com o valor exato em reais.",
        ),
      ], model);
    }
    parsedActions[0].date = explicitOccurredDate(message);
  }
  return await finish(parsedActions, model);
});
