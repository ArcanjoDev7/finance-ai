import assert from "node:assert/strict";
import {
  directCommands,
  fetchPages,
  ledgerTotals,
  monthBounds,
} from "./finance.ts";

const now = new Date("2026-12-02T15:00:00Z");

Deno.test("money, dates, and crypto units are distinct", () => {
  for (
    const [command, expected] of [
      ["Paguei 50 no mercado em 02/12/2026", 50],
      ["Gastei 50 no mercado dia 07", 50],
      ["@receita salário 2k", 2000],
      ["@despesa mercado 8.50", 8.50],
      ["Comprei 2 BTC por R$ 1.250,50", 1250.5],
      ["Comprei PETR4 por R$ 180", 180],
    ] as const
  ) {
    assert.equal(directCommands(command, now)?.[0].amount, expected, command);
  }
  for (
    const command of [
      "Comprei 2 BTC",
      "@despesa estorno -50",
      "Não gastei 50 no mercado",
    ]
  ) {
    assert.equal(
      directCommands(command, now)?.[0].intent,
      "needs_clarification",
      command,
    );
  }
});

Deno.test("card expenses and supported crypto spellings remain distinct", () => {
  const expense = directCommands("Paguei 50 no cartão", now)?.[0];
  assert.equal(expense?.intent, "create_expense");
  assert.equal(expense?.account, "Cartão");
  assert.equal(
    directCommands("@cripto ethereuiiimm 5000", now)?.[0].investment,
    "ETH",
  );
  const conversion = directCommands("Converti BTC em ETH por R$ 300", now)?.[0];
  assert.equal(conversion?.intent, "create_crypto_conversion");
  assert.equal(conversion?.investment, "BTC");
  assert.equal(conversion?.destinationInvestment, "ETH");
});

Deno.test("independent movements keep their own dates and amounts", () => {
  assert.deepEqual(
    directCommands("Gastei 50 no mercado e 20 na farmácia", now)?.map((
      action,
    ) => action.amount),
    [50, 20],
  );
  const mixed = directCommands("Gastei 50 no mercado e recebi 200", now);
  assert.deepEqual(mixed?.map((action) => action.intent), [
    "create_expense",
    "create_income",
  ]);
  const tagged = directCommands(
    "@despesa mercado 50 ontem; @despesa farmácia 20 hoje",
    now,
  );
  assert.deepEqual(tagged?.map((action) => action.date), [
    "2026-12-01",
    "2026-12-02",
  ]);
  assert.equal(
    directCommands("Paguei 50 hoje", new Date("2026-12-02T01:00:00Z"))?.[0]
      .date,
    "2026-12-01",
  );
  assert.deepEqual(monthBounds(now, -1).map((bound) => bound.toISOString()), [
    "2026-11-01T03:00:00.000Z",
    "2026-12-01T03:00:00.000Z",
  ]);
});

Deno.test("purchase, conversion and sale do not inflate net worth", () => {
  const totals = ledgerTotals([
    {
      id: "1",
      transaction_type: "income",
      amount_minor: 100000,
      metadata: null,
    },
    {
      id: "2",
      transaction_type: "crypto_buy",
      amount_minor: 40000,
      metadata: { investment: "Bitcoin" },
    },
    {
      id: "3",
      transaction_type: "crypto_conversion",
      amount_minor: 40000,
      metadata: {
        intent: "create_crypto_conversion",
        investment: "BTC",
        destinationInvestment: "Ethereum",
      },
    },
    {
      id: "4",
      transaction_type: "crypto_sell",
      amount_minor: 40000,
      metadata: { investment: "ETH" },
    },
  ]);
  assert.equal(totals.cash, 100000);
  assert.equal(totals.netWorth, 100000);
  assert.equal(totals.crypto.get("BTC"), 0);
  assert.equal(totals.crypto.get("ETH"), 0);
});

Deno.test("paginated reads continue through a server response cap", async () => {
  const source = Array.from(
    { length: 1009 },
    (_, i) => ({ id: String(i).padStart(4, "0") }),
  );
  const rows = await fetchPages(async (after, size) => ({
    data: source.filter((row) => after == null || row.id > after).slice(
      0,
      Math.min(size, 300),
    ),
    error: null,
  }));
  assert.deepEqual(rows, source);
});
