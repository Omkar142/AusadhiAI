# Gateway (deferred gated cycle — contract ready, nothing deployed)

This directory intentionally contains no secret-bearing code in the
MOCK_LOCAL milestone. The production-compatible contract the future
Cloudflare Worker must implement is frozen in `specs/API_CONTRACTS.md`
(`/v1/enroll`, `/v1/analyze`, `/v1/revoke`, `/healthz`), schema 1.1 in
`specs/contracts/proposal.schema.json`, trust rules in
`specs/AI_OUTPUT_AND_TRUST.md`, and atomic-budget/owner-deploy rules in
`specs/RELEASE_AND_OPERATIONS.md`.

App-side seam already implemented: `AiProvider.analyze(AnalyzeRequest)`
in `apps/mobile/lib/domain/models.dart` — connected mode swaps
`MockAiProvider` for a gateway client behind the identical interface,
with enrolment-token auth (OS secure storage), bounded media, typed
errors and fail-closed behaviour. Owner gates G2/G3 must complete
before any deployment; agents never deploy.
