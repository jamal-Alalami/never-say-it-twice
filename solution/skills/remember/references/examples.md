# Worked examples

Each example shows what the person said, the `nsit add` command, and the one-line confirmation.

## 1. A decision, with a reason

> "Let's use zod for validation, yup fights TypeScript strict mode."

```bash
nsit add --kind decision --subject validation-library --text 'Use zod for validation, not yup.' --why 'yup fights TypeScript strict mode' --topic validation --topic schema --topic zod --topic yup
```

`Remembered D-001: Use zod for validation, not yup (why: yup fights TypeScript strict mode).`

## 2. A temporary rule

> "Don't touch the billing page until the redesign branch is merged, Sam is rewriting it."

```bash
nsit add --kind rule --subject billing-freeze --text 'Leave src/pages/billing alone.' --why 'Sam is rewriting it on the redesign branch' --path 'src/pages/billing/**' --until-merged redesign --anchor src/pages/billing --check-tool Edit --check-tool Write --check-tool MultiEdit --check-path 'src/pages/billing/**' --enforce block
```

`Remembered R-001: Leave src/pages/billing alone until redesign is merged (why: Sam is rewriting it on the redesign branch).`

## 3. A path rule

> "Never edit a migration once it has shipped; add a new one. Old ones get replayed in prod."

```bash
nsit add --kind rule --subject migrations --text 'Never edit an existing migration; add a new one instead.' --why 'shipped migrations are replayed in production' --path 'migrations/**' --check-tool Edit --check-tool MultiEdit --check-path 'migrations/**' --alternative 'a new migration file' --enforce block
```

`Remembered R-002: Never edit an existing migration; add a new one instead (why: shipped migrations are replayed in production).`

Write is left out of `check.tools` on purpose: creating a new migration file has to stay allowed.

## 4. A lesson from a failure and a fix

> `npm test` failed with a workspace lockfile error, then `pnpm test --filter api` passed. The person agreed it was worth keeping.

```bash
nsit add --kind lesson --subject package-manager --text 'Run tests with pnpm (pnpm test --filter <pkg>), not npm.' --why 'npm test fails on the pnpm workspace lockfile' --said-by claude --command '^npm( |$)' --check-tool Bash --check-pattern '^npm( |$)' --alternative pnpm --enforce block_after
```

`Remembered L-001: Run tests with pnpm, not npm (why: npm test fails on the pnpm workspace lockfile).`

## 5. Correcting a line in CLAUDE.md

> "We moved off Jest last week, it's Vitest now."

First search `CLAUDE.md` for the subject. If it holds the person's own line `Run tests with Jest.`, propose an `Edit` to that line (`Run tests with Vitest.`) and show the diff. Then record the decision, so a future contradiction is noticed:

```bash
nsit add --kind decision --subject test-runner --text 'Use Vitest for tests, not Jest.' --why 'the project moved off Jest' --topic test --topic tests --topic jest --topic vitest --anchor vitest.config.ts
```

`Remembered D-002: Use Vitest for tests, not Jest (why: the project moved off Jest). I also proposed updating your CLAUDE.md line.`

## 6. A message that contains a secret

> "Deploys use the Stripe key in .env, it's sk-live-… (the actual key pasted here), run make deploy."

Keep what matters and leave the secret out. Name it by a placeholder:

```bash
nsit add --kind fact --subject deploy --text 'Deploy with make deploy; it reads the Stripe key from <STRIPE_KEY> in .env.' --why 'the person described the deploy flow' --command '^make deploy'
```

`Remembered F-001: Deploy with make deploy; it reads the Stripe key from <STRIPE_KEY> in .env. I did not store the key itself.`

If a secret slips into a value anyway, nsit redacts it, and refuses the entry (exit code 3) when the text is nothing but the secret.
