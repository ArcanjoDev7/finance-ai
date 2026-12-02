export type FinanceAction = {
  intent: string;
  amount?: number;
  answer?: string;
  currency?: string;
  category?: string;
  description?: string;
  date?: string;
  account?: string;
  quantity?: number;
  investment?: string;
  destinationInvestment?: string;
  occurred_at?: string;
  investmentType?: string;
  yieldDescription?: string;
  bank?: string;
  wallet?: string;
  confidence: number;
  savedTransactionId?: string;
  actions?: FinanceAction[];
};

export function parseFinanceAction(value: unknown): FinanceAction {
  if (value == null || typeof value !== "object" || Array.isArray(value)) {
    throw new Error("A IA não retornou uma ação válida.");
  }
  const candidate = value as Partial<FinanceAction>;
  if (typeof candidate.intent !== "string" || !candidate.intent.trim()) {
    throw new Error("A IA não retornou um intent válido.");
  }

  const aliases: Record<string, string> = {
    income: "create_income",
    expense: "create_expense",
    investment: "create_investment",
    savings: "create_investment",
    saving: "create_investment",
    crypto_purchase: "create_crypto_purchase",
    crypto_buy: "create_crypto_purchase",
    crypto_sale: "create_crypto_sale",
    crypto_sell: "create_crypto_sale",
    reset: "reset_account",
    zero_account: "reset_account",
    clear_account: "reset_account",
  };
  const rawIntent = candidate.intent.trim().toLowerCase();
  const intent = aliases[rawIntent] ?? rawIntent;
  const allowedIntents = new Set([
    "create_expense",
    "create_income",
    "create_investment",
    "create_crypto_purchase",
    "create_crypto_sale",
    "create_crypto_conversion",
    "reset_account",
    "financial_guidance",
    "needs_clarification",
  ]);
  if (!allowedIntents.has(intent)) throw new Error("Intent não permitido.");

  const amount = typeof candidate.amount === "number" &&
      Number.isFinite(candidate.amount) && candidate.amount >= 0.01 &&
      candidate.amount <= Number.MAX_SAFE_INTEGER / 100
    ? candidate.amount
    : undefined;
  const confidence = typeof candidate.confidence === "number" &&
      Number.isFinite(candidate.confidence)
    ? Math.max(0, Math.min(1, candidate.confidence))
    : 0;
  const action: FinanceAction = { intent, amount, confidence };
  for (
    const field of [
      "answer",
      "category",
      "description",
      "date",
      "account",
      "investment",
      "destinationInvestment",
      "investmentType",
      "yieldDescription",
      "bank",
      "wallet",
    ] as const
  ) {
    if (typeof candidate[field] === "string") {
      action[field] = candidate[field].trim().slice(0, 2000);
    }
  }
  action.currency = typeof candidate.currency === "string"
    ? candidate.currency.toUpperCase()
    : "BRL";
  if (
    typeof candidate.quantity === "number" &&
    Number.isFinite(candidate.quantity) && candidate.quantity > 0
  ) action.quantity = candidate.quantity;
  return action;
}

export function parseModelPayload(content: string): FinanceAction[] {
  const json = content
    .trim()
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/, "");
  const parsed = JSON.parse(json) as unknown;
  const candidates = Array.isArray(parsed)
    ? parsed
    : parsed != null && typeof parsed === "object" &&
        Array.isArray((parsed as { actions?: unknown }).actions)
    ? (parsed as { actions: unknown[] }).actions
    : [parsed];
  if (candidates.length === 0 || candidates.length > 10) {
    throw new Error("Quantidade de ações inválida.");
  }
  return candidates.map(parseFinanceAction);
}

export function transactionTypeFor(intent: string) {
  switch (intent) {
    case "create_expense":
      return "expense";
    case "create_income":
      return "income";
    case "create_investment":
      return "investment";
    case "create_crypto_purchase":
      return "crypto_buy";
    case "create_crypto_sale":
      return "crypto_sell";
    case "create_crypto_conversion":
      return "crypto_conversion";
    default:
      return null;
  }
}

export function normalizeText(value: string) {
  return value
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase();
}

function cleanMovementDescription(value: string, fallback: string) {
  const cleaned = value
    .replace(/^@\w+\s*/i, "")
    .replace(/(?:r\$\s*)?\d[\d.,]*/gi, "")
    .replace(
      /\b(comprei|cmprei|comprrei|adquiri|gastei|paguei|recebi|ganhei|caiu|depositaram|conto|reais)\b/gi,
      " ",
    )
    .replace(/\b(por|de|em|no|na|do|da)\b/gi, " ")
    .replace(/\s+/g, " ")
    .trim();
  if (!cleaned) return fallback;
  return cleaned[0].toUpperCase() + cleaned.slice(1);
}

const numericDate =
  /\b(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}\/\d{1,2}(?:\/\d{2,4})?|\d{1,2}[-.]\d{1,2}[-.]\d{4})\b/g;
const namedDate =
  /\b\d{1,2}\s+de\s+(?:janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)(?:\s+de\s+\d{4})?\b/g;

export function parseBrlAmount(value: string, requireMoneyMarker = false) {
  const normalizedText = normalizeText(value);
  if (/\b(?:usd|eur|dolar(?:es)?|euros?)\b|(?:us\$|€)/.test(normalizedText)) {
    return undefined;
  }
  const clean = normalizedText
    .replace(numericDate, " ")
    .replace(namedDate, " ")
    .replace(/\bdia\s+\d{1,2}\b/g, " ")
    .replace(/\b[a-z]+\d+[a-z0-9]*\b/g, " ")
    .replace(/\b\d{1,2}:\d{2}\b/g, " ");
  const amounts = [
    ...clean.matchAll(
      /(?<![\w.,])(?:(r\$)\s*)?([-−+]?\s*\d+(?:[.,]\d+)*)(k\b|\s*(?:reais|conto(?:s)?)\b)?/g,
    ),
  ];
  const marked = amounts.filter((match) =>
    match[1] || match[3]?.trim() ||
    /\bpor\s*$/.test(clean.slice(0, match.index))
  );
  const candidates = marked.length ? marked : requireMoneyMarker ? [] : amounts;
  if (candidates.length !== 1) return undefined;
  const [, , raw, suffix] = candidates[0];
  const valueText = raw.trim();
  const valid =
    /^(?:\+?\d+(?:[,.]\d{1,2})?|\+?\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?)$/;
  if (!valid.test(valueText)) return undefined;
  const normalized = /[.]\d{3}(?:[.,]|$)/.test(valueText)
    ? valueText.replaceAll(".", "").replace(",", ".")
    : valueText.replace(",", ".");
  const amount = Number(normalized) * (suffix === "k" ? 1000 : 1);
  return amount >= 0.01 && amount <= Number.MAX_SAFE_INTEGER / 100
    ? amount
    : undefined;
}

export function clarification(answer: string): FinanceAction {
  return { intent: "needs_clarification", answer, confidence: 1 };
}

export function isNonStatement(text: string) {
  return text.includes("?") ||
    /\b(quanto|como|posso|devo|vou|quero|pretendo|nao|nunca|jamais|talvez|exemplo|simule|simular|se)\b/
      .test(text);
}

function canonicalCryptoAssets(value: string, exactLabel = false) {
  const text = normalizeText(value);
  const assets: Array<[RegExp, string]> = [
    [/\b(bitcoin|biticoin|bitcon|btc)\b/, "BTC"],
    [/\b(ethereum|etherium|ether|eth)\b/, "ETH"],
    [/\b(binance coin|bnb)\b/, "BNB"],
    [/\b(solana|sol)\b/, "SOL"],
    [/\b(cardano|ada)\b/, "ADA"],
    [/\b(dogecoin|dogcoin|dog coin|doge)\b/, "DOGE"],
    [/\b(ripple|xrp)\b/, "XRP"],
    [/\b(tether|usdt)\b/, "USDT"],
    [/\b(usd coin|usdc)\b/, "USDC"],
    [/\b(avalanche|avax)\b/, "AVAX"],
    [/\b(polkadot|dot)\b/, "DOT"],
    [/\b(chainlink|link)\b/, "LINK"],
    [/\b(litecoin|ltc)\b/, "LTC"],
    [/\b(tron|trx)\b/, "TRX"],
    [/\b(toncoin|ton)\b/, "TON"],
    [/\b(shiba inu|shib)\b/, "SHIB"],
  ];

  return assets.flatMap(([pattern, ticker]) => {
    const match = pattern.exec(text);
    if (!match || (exactLabel && match[0] !== text.trim())) return [];
    // "sol" and "link" are also ordinary Portuguese words.
    if (
      !exactLabel && (ticker === "SOL" || ticker === "LINK") &&
      match[0] === ticker.toLowerCase() &&
      !new RegExp("\\b" + ticker + "\\b").test(value) &&
      !/\b(cripto|criptomoeda)\b/.test(text)
    ) return [];
    return [{ ticker, index: match.index }];
  }).sort((left, right) => left.index - right.index).map(({ ticker }) =>
    ticker
  );
}

export function canonicalCryptoAsset(value: string) {
  return canonicalCryptoAssets(value)[0];
}

function canonicalBank(value: string) {
  const text = normalizeText(value);
  const banks: Array<[RegExp, string]> = [
    [/\bnubank\b/, "Nubank"],
    [/\bitau\b/, "Itaú"],
    [/\bbradesco\b/, "Bradesco"],
    [/\bsantander\b/, "Santander"],
    [/\b(banco do brasil|bb)\b/, "Banco do Brasil"],
    [/\bcaixa\b/, "Caixa"],
    [/\b(banco inter|inter)\b/, "Inter"],
    [/\bc6\b/, "C6 Bank"],
    [/\bbtg\b/, "BTG Pactual"],
    [/\bxp\b/, "XP"],
    [/\bpicpay\b/, "PicPay"],
    [/\bmercado pago\b/, "Mercado Pago"],
    [/\bneon\b/, "Neon"],
    [/\bsafra\b/, "Safra"],
  ];
  return banks.find(([pattern]) => pattern.test(text))?.[1];
}

function canonicalMarketAsset(value: string) {
  const text = normalizeText(value);
  const ticker = text.match(/\b([a-z]{4}\d{1,2})\b/)?.[1];
  if (ticker) return ticker.toUpperCase();
  if (/\bcdb\b/.test(text)) return "CDB";
  if (/\blci\b/.test(text)) return "LCI";
  if (/\blca\b/.test(text)) return "LCA";
  if (/\btesouro\b/.test(text)) return "Tesouro Direto";
  return undefined;
}

function cryptoAction(message: string, tagged = false): FinanceAction | null {
  const text = normalizeText(message);

  const assets = canonicalCryptoAssets(
    tagged ? message.replace(/^@\w+/, "cripto") : message,
  );
  if (tagged && assets.length === 0) {
    const typo = text.match(/\b(ethereu+i+m+|bitcoi+n+|dogecoi+n+)\b/)?.[1];
    if (typo) {
      assets.push(
        typo.startsWith("ether")
          ? "ETH"
          : typo.startsWith("doge")
          ? "DOGE"
          : "BTC",
      );
    }
  }
  if (
    !tagged &&
    (!assets.length ||
      !/\b(comprei|cmprei|comprrei|adquiri|gastei|paguei|vendi|converti|troquei)\b/
        .test(text))
  ) return null;
  const conversion = /\b(converti|conversao|troquei)\b/.test(text);
  const sale = /\b(vendi|venda|saquei|resgatei)\b/.test(text);
  if (
    (conversion && assets.length !== 2) || (!conversion && assets.length !== 1)
  ) {
    return clarification(
      conversion
        ? "Informe o ativo de origem e o de destino da conversão."
        : "Informe o nome ou ticker de um criptoativo por lançamento.",
    );
  }
  const amount = parseBrlAmount(message, !tagged);
  if (!amount) {
    return clarification(
      "Informe o valor da operação em reais, por exemplo R$ 100.",
    );
  }
  const [investment, destinationInvestment] = assets;
  const intent = conversion
    ? "create_crypto_conversion"
    : sale
    ? "create_crypto_sale"
    : "create_crypto_purchase";
  return {
    intent,
    amount,
    currency: "BRL",
    investment,
    destinationInvestment,
    description: conversion
      ? investment + " → " + destinationInvestment
      : investment,
    confidence: 1,
  };
}

function directCompletedInvestment(message: string): FinanceAction | null {
  const text = normalizeText(message);

  const saved = /\b(guardei|poupei|separei)\b/.test(text);
  const investment = canonicalMarketAsset(text) ??
    (saved ? "Reserva" : undefined);
  if (
    !investment ||
    (!saved &&
      !/\b(investi|apliquei|comprei|cmprei|comprrei|adquiri)\b/.test(text))
  ) return null;
  if (isNonStatement(text)) return null;
  const amount = parseBrlAmount(message);
  if (!amount) {
    return {
      intent: "needs_clarification",
      investment,
      answer: `Qual foi o valor investido em ${investment}?`,
      confidence: 1,
    };
  }
  return {
    intent: "create_investment",
    amount,
    currency: "BRL",
    investment,
    bank: canonicalBank(text) ?? "Carteira principal",
    description: `${investment} · Compra`,
    confidence: 1,
  };
}

function directCompletedBankIncome(message: string): FinanceAction | null {
  const text = normalizeText(message);
  const bank = canonicalBank(text);
  if (!/\b(recebi|ganhei|caiu|depositaram|salario)\b/.test(text)) return null;
  if (isNonStatement(text)) return null;
  const amount = parseBrlAmount(message);
  if (!amount) {
    return {
      intent: "needs_clarification",
      bank,
      answer: bank
        ? `Qual foi o valor recebido no ${bank}?`
        : "Qual foi o valor recebido?",
      confidence: 1,
    };
  }
  const description = /\bsalario\b/.test(text)
    ? "Salário"
    : bank
    ? `Recebimento · ${bank}`
    : cleanMovementDescription(message, "Receita");
  return {
    intent: "create_income",
    amount,
    currency: "BRL",
    category: "Receitas",
    bank,
    account: bank ?? "Conta principal",
    description,
    confidence: 1,
  };
}

function directCompletedPurchase(message: string): FinanceAction | null {
  const text = normalizeText(message);
  if (!/\b(comprei|cmprei|comprrei|adquiri|gastei|paguei)\b/.test(text)) {
    return null;
  }
  if (isNonStatement(text)) return null;
  if (
    canonicalCryptoAsset(message) || canonicalMarketAsset(text) ||
    /\b(cripto|acao|acoes|etf|fii|fundo)\b/.test(text)
  ) {
    return null;
  }
  const amount = parseBrlAmount(message);
  if (!amount) {
    return clarification("Informe um único valor por despesa, em reais.");
  }
  const category =
    /\b(mercado|supermercado|comida|lanche|restaurante)\b/.test(text)
      ? "Alimentação"
      : /\b(farmacia|remedio|consulta|medico)\b/.test(text)
      ? "Saúde"
      : /\b(uber|onibus|combustivel|gasolina|transporte)\b/.test(text)
      ? "Transporte"
      : /\b(roupa|calcado|sapato|shopping)\b/.test(text)
      ? "Compras"
      : "Outros";
  return {
    intent: "create_expense",
    amount,
    currency: "BRL",
    category,
    description: cleanMovementDescription(message, "Despesa"),
    account: /\b(cartao|credito|fatura)\b/.test(text)
      ? "Cartão"
      : "Conta principal",
    confidence: 1,
  };
}

function directTaggedCommand(message: string): FinanceAction | null {
  const text = normalizeText(message).trim();
  const match = text.match(
    /^@(cripto|crypto|despesa|dispesa|gasto|saida|cartao|receita|entrada|salario|investimento|investir)\b\s*(.*)$/,
  );
  if (!match) return null;

  const [, rawTag, details] = match;
  if (rawTag === "cripto" || rawTag === "crypto") {
    return cryptoAction(message, true);
  }
  const amount = parseBrlAmount(details);
  if (!amount) {
    return {
      intent: "needs_clarification",
      answer:
        `Informe o valor no mesmo comando. Exemplo: @${rawTag} Bitcoin 100`,
      confidence: 1,
    };
  }

  const description = details
    .replace(/(?:r\$\s*)?\d[\d.,]*/gi, "")
    .replace(
      /\b(por|de|em|no|na|do|da|comprei|compra|vendi|venda|recebi|gastei|paguei|investi|conto|reais)\b/gi,
      " ",
    )
    .replace(/\s+/g, " ")
    .trim();
  const common = {
    amount,
    currency: "BRL",
    description: description || "Movimentação",
    confidence: 1,
  };

  if (["despesa", "dispesa", "gasto", "saida", "cartao"].includes(rawTag)) {
    const category =
      /\b(mercado|supermercado|comida|lanche|restaurante)\b/.test(details)
        ? "Alimentação"
        : /\b(farmacia|remedio|consulta|medico)\b/.test(details)
        ? "Saúde"
        : /\b(uber|onibus|combustivel|gasolina|transporte)\b/.test(details)
        ? "Transporte"
        : "Outros";
    return {
      ...common,
      intent: "create_expense",
      category,
      account:
        rawTag === "cartao" || /\b(cartao|credito|fatura)\b/.test(details)
          ? "Cartão"
          : "Conta principal",
    };
  }

  if (["receita", "entrada", "salario"].includes(rawTag)) {
    const bank = canonicalBank(details);
    return {
      ...common,
      intent: "create_income",
      category: "Receitas",
      bank,
      account: bank,
      description: bank ? `Recebimento · ${bank}` : "Receita",
    };
  }

  if (rawTag === "investimento" || rawTag === "investir") {
    return {
      ...common,
      intent: "create_investment",
      investment: canonicalMarketAsset(details) ??
        (description || "Investimento"),
      bank: canonicalBank(details) ?? "Carteira principal",
    };
  }

  return null;
}

const fragmentTag =
  /^@(cripto|crypto|despesa|dispesa|gasto|saida|cartao|receita|entrada|salario|investimento|investir)\b/;

export function directCommands(
  message: string,
  now = new Date(),
): FinanceAction[] | null {
  const text = normalizeText(message);
  if (isNonStatement(text)) {
    return /\b(nao|nunca|jamais|talvez|exemplo|simule|simular|se)\b/.test(text)
      ? [
        clarification(
          "Nenhuma movimentação foi registrada. Descreva apenas operações que aconteceram.",
        ),
      ]
      : null;
  }
  const parts = message.trim().split(
    /(?:[;\n]+|\s+(?:e\s+)?(?=@\w+)|\s*,?\s+e\s+(?=(?:comprei|cmprei|comprrei|adquiri|gastei|paguei|recebi|ganhei|investi|apliquei|vendi|converti|troquei)\b|\d|r\$))/i,
  )
    .map((part) => part.trim()).filter(Boolean);
  if (parts.length > 10) {
    return [clarification("Envie até 10 movimentações por mensagem.")];
  }
  const actions: FinanceAction[] = [];
  for (const [index, part] of parts.entries()) {
    const tagged = fragmentTag.test(normalizeText(part));
    let action = tagged ? directTaggedCommand(part) : cryptoAction(part) ??
      directCompletedInvestment(part) ?? directCompletedBankIncome(part) ??
      directCompletedPurchase(part);
    const previousAction = actions.at(-1);
    if (
      !action && index > 0 && /^\s*(?:r\$\s*)?\d/i.test(part) &&
      previousAction?.intent === "create_expense"
    ) {
      action = directCompletedPurchase("Gastei " + part);
    }
    if (!action && parts.length === 1) return null;
    if (!action || action.intent === "needs_clarification") {
      return [
        action ??
          clarification(
            "Separe as movimentações em comandos completos para registrar todas.",
          ),
      ];
    }
    action.date = explicitOccurredDate(part, now);
    actions.push(action);
  }
  return actions.length ? actions : null;
}

const financeTimeZone = "America/Sao_Paulo";
const financeCalendar = new Intl.DateTimeFormat("en-CA", {
  timeZone: financeTimeZone,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});
function calendarDate(date: Date) {
  const parts = Object.fromEntries(
    financeCalendar.formatToParts(date).map(({ type, value }) => [type, value]),
  );
  return new Date(
    Date.UTC(Number(parts.year), Number(parts.month) - 1, Number(parts.day)),
  );
}

function isoDate(value: Date) {
  return value.toISOString().slice(0, 10);
}

function validDate(year: number, month: number, day: number) {
  const date = new Date(Date.UTC(year, month - 1, day));
  return date.getUTCFullYear() === year && date.getUTCMonth() === month - 1 &&
    date.getUTCDate() === day;
}

export function explicitOccurredDate(message: string, now = new Date()) {
  const normalized = normalizeText(message);
  const localDay = calendarDate(now);
  if (/\bhoje\b/.test(normalized)) return isoDate(localDay);
  if (/\bontem\b/.test(normalized)) {
    const yesterday = new Date(localDay);
    yesterday.setUTCDate(yesterday.getUTCDate() - 1);
    return isoDate(yesterday);
  }

  const isoMatch = normalized.match(
    /\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b/,
  );
  if (isoMatch) {
    const [, yearText, monthText, dayText] = isoMatch;
    const year = Number(yearText);
    const month = Number(monthText);
    const day = Number(dayText);
    if (validDate(year, month, day)) {
      return `${yearText}-${monthText.padStart(2, "0")}-${
        dayText.padStart(2, "0")
      }`;
    }
  }

  const simpleDay = normalized.match(/\bdia\s+(\d{1,2})\b(?!\s+de|[\d/.:-])/);
  if (simpleDay) {
    const [year, month, day] = [
      localDay.getUTCFullYear(),
      localDay.getUTCMonth() + 1,
      Number(simpleDay[1]),
    ];
    if (validDate(year, month, day)) {
      return isoDate(new Date(Date.UTC(year, month - 1, day)));
    }
  }

  const brMatch =
    normalized.match(/\b(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?\b/) ??
      normalized.match(/\b(\d{1,2})[.-](\d{1,2})[.-](20\d{2})\b/);
  if (brMatch) {
    const [, dayText, monthText, yearText] = brMatch;
    const year = yearText == null
      ? localDay.getUTCFullYear()
      : yearText.length === 2
      ? 2000 + Number(yearText)
      : Number(yearText);
    const month = Number(monthText);
    const day = Number(dayText);
    if (validDate(year, month, day)) {
      return `${year}-${monthText.padStart(2, "0")}-${
        dayText.padStart(2, "0")
      }`;
    }
  }

  const namedMatch = normalized.match(
    /\b(\d{1,2})\s+de\s+(janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)(?:\s+de\s+(20\d{2}))?\b/,
  );
  if (namedMatch) {
    const months: Record<string, number> = {
      janeiro: 1,
      fevereiro: 2,
      marco: 3,
      abril: 4,
      maio: 5,
      junho: 6,
      julho: 7,
      agosto: 8,
      setembro: 9,
      outubro: 10,
      novembro: 11,
      dezembro: 12,
    };
    const [, dayText, monthName, yearText] = namedMatch;
    const year = yearText == null
      ? localDay.getUTCFullYear()
      : Number(yearText);
    const month = months[monthName];
    const day = Number(dayText);
    if (month != null && validDate(year, month, day)) {
      return `${year}-${String(month).padStart(2, "0")}-${
        dayText.padStart(2, "0")
      }`;
    }
  }

  return undefined;
}

export type LedgerRow = {
  id: string;
  amount_minor: number | string;
  transaction_type: string;
  metadata: Record<string, string> | null;
};

export function monthBounds(now: Date, offset = 0) {
  const day = calendarDate(now);
  const year = day.getUTCFullYear();
  const month = day.getUTCMonth() + offset;
  // São Paulo currently operates at UTC-03:00.
  return [
    new Date(Date.UTC(year, month, 1, 3)),
    new Date(Date.UTC(year, month + 1, 1, 3)),
  ];
}

function ledgerCryptoLabel(value: unknown): string | undefined {
  const label = typeof value === "string" ? value.trim() : "";
  if (!label) return undefined;
  return canonicalCryptoAssets(label, true)[0] ?? label.toUpperCase();
}

export function ledgerTotals(rows: LedgerRow[], opening = 0) {
  let cash = opening;
  let investments = 0;
  const crypto = new Map<string, number>();
  const applyCrypto = (asset: string, amount: number) =>
    crypto.set(asset, (crypto.get(asset) ?? 0) + amount);
  for (const row of rows) {
    const amount = Number(row.amount_minor);
    const type = row.transaction_type;
    const source = ledgerCryptoLabel(row.metadata?.investment) ?? "CRIPTO";
    if (
      type === "crypto_conversion" ||
      row.metadata?.intent === "create_crypto_conversion"
    ) {
      const destination = ledgerCryptoLabel(
        row.metadata?.destinationInvestment,
      );
      if (destination) {
        applyCrypto(source, -amount);
        applyCrypto(destination, amount);
      }
      continue;
    }
    if (type === "income" || type === "refund") cash += amount;
    if (type === "expense") cash -= amount;
    if (type === "investment") {
      cash -= amount;
      investments += amount;
    }
    if (type === "crypto_buy") {
      cash -= amount;
      applyCrypto(source, amount);
    }
    if (type === "crypto_sell") {
      cash += amount;
      applyCrypto(source, -amount);
    }
  }
  return {
    cash,
    investments,
    crypto,
    netWorth: cash + investments +
      [...crypto.values()].reduce(
        (total, amount) => total + Math.max(0, amount),
        0,
      ),
  };
}

export async function fetchPages<T extends { id: string }>(
  getPage: (
    after: string | undefined,
    pageSize: number,
  ) => PromiseLike<{ data: T[] | null; error: unknown }>,
): Promise<T[]> {
  const rows: T[] = [];
  const size = 500;
  let after: string | undefined;
  for (;;) {
    const { data, error } = await getPage(after, size);
    if (error || !data) throw new Error("QUERY_FAILED");
    rows.push(...data);
    if (!data.length) return rows;
    after = data[data.length - 1].id;
  }
}
