# Publicação no GitHub Pages

O workflow publica o app a partir da branch `main` e usa Flutter 3.44.0.

## Configuração

1. Habilite o GitHub Pages com a origem **GitHub Actions**.
2. Defina `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` nas variáveis do environment `production`.
3. Adicione a URL pública do app ao Site URL e às Redirect URLs do Supabase Auth.
4. Configure `GEMINI_API_KEY` no Supabase para conversas que exigem o Gemini. Os lançamentos manuais, os comandos reconhecidos pelo servidor e as consultas diretas usam o Supabase.

A URL e a chave publicável ficam no cliente. Chaves privadas e de serviço devem ficar no Supabase.

## Ordem de publicação

Com a Supabase CLI 3.x, informe o identificador de produção e aplique as migrations antes de publicar a função Edge `chat`. A versão web usa essas duas atualizações para salvar lançamentos manuais e comandos.

```sh
supabase db push --remote="$SUPABASE_PROJECT_REF" --dry-run --skip-vault
supabase db push --remote="$SUPABASE_PROJECT_REF" --skip-vault
supabase functions deploy chat --remote="$SUPABASE_PROJECT_REF" --use-api
```

Em seguida, integre a alteração à `main` para publicar o Flutter Web. Confira o workflow em GitHub Actions e valide um lançamento manual e seu carregamento após atualizar a página.

As migrations recalculam saldos e relatórios existentes e reclassificam como conversões os lançamentos antigos identificados pelo campo de intenção. Conversões antigas cujo ativo de destino não foi registrado continuam com esse campo vazio.

## Validação local

```sh
deno check supabase/functions/chat/index.ts
deno test supabase/functions/chat/finance_test.ts
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/regression/finance_integrity.sql
```

Execute o teste SQL em um banco de desenvolvimento com as migrations aplicadas. Ele usa dados fictícios e encerra a transação com rollback.

## Rollback

Reverter o deploy web pelo GitHub Actions seleciona a versão anterior do frontend. Para reverter mudanças do banco ou da função Edge, trate os componentes separadamente e mantenha as migrations compatíveis com a versão web ativa.
