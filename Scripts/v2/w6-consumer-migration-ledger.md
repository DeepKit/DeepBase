# Wave 6 Downstream Consumer Migration Ledger (`DeepBase.LLM` Strangler)

> Scope: Downstream repositories in `Scripts/v2/36-repo-dependency-closure.json` still importing deleted Wave 3 legacy DB-bound `Core\DeepBase.LLM*` / `Persistence\DeepBase.Persistence.LLM.FireDAC.pas` units.
> Mainline `DeepBase` W3 removed the legacy 6k-LOC DB prompt/billing tree from `DeepBaseLLM.dpk` (`rtl, DeepBaseCore, DeepBaseServices`) in favor of `Features\DeepBase.LLM.Client.pas` (`ILLMClient`, `ILLMAdmin`), `Features\DeepBase.LLM.Service.pas` (`TLLMService`, `LLM()`, `LLMAdmin()`, `InvokeCanonical`), `Features\DeepBase.LLM.Codecs.pas`, and `Features\DeepBase.LLM.Catalog.pas` (declarative `data\llm\DeepBase.*.json`).

## Downstream Repos Pending W6 Migration (5)

| Downstream Repo | Legacy Units Referenced (`36-repo-dependency-closure.json`) | W6 Strangler Target (`DeepBaseLLM.dpk`) | Notes / Action for W6 |
| --- | --- | --- | --- |
| `ArtifactOS` | `DeepBase.LLM`, `DeepBase.Persistence.LLM.FireDAC` | `DeepBase.LLM.Client` (`ILLMClient`, `ILLMAdmin`), `DeepBase.LLM.Service` (`TLLMService`), `DeepBase.LLM.Types` | Replace `TDeepBaseLLM` / `ILLMStorage` DB prompt-store calls with `LLM()` / `TLLMService` + declarative `DeepBase.Models.json` / `DeepBase.Endpoints.json`. |
| `DeepClip` | `DeepBase.LLM` | `DeepBase.LLM.Client` (`ILLMClient`), `DeepBase.LLM.Service` (`LLM()`), `DeepBase.LLM.Types` | Switch chat/completion calls from legacy `TDeepBaseLLM` to `ILLMClient.Chat` / `ChatWithHistory` / `TLLMService.InvokeCanonical`. |
| `DeepCompare` | `DeepBase.LLM`, `DeepBase.LLM.HTTP`, `DeepBase.LLM.Providers`, `DeepBase.LLM.Types`, `DeepBase.Persistence.LLM.FireDAC` | `DeepBase.LLM.HTTP`, `DeepBase.LLM.Providers`, `DeepBase.LLM.Types`, `DeepBase.LLM.Codecs`, `DeepBase.LLM.Catalog`, `DeepBase.LLM.Service` | Drop `DeepBase.LLM` + `DeepBase.Persistence.LLM.FireDAC` storage setup; migrate HTTP/provider usage to `TLLMService` / `TLlmRouterExecutor` + `TLLMConfigStore`. |
| `DeepFlow` | `DeepBase.LLM` | `DeepBase.LLM.Client` (`ILLMClient`), `DeepBase.LLM.Service` (`LLM()`), `DeepBase.LLM.Types` | Migrate remaining `DeepBase.LLM` references onto `ILLMClient` / `TLLMService` canonical invocation. |
| `DeepShine` | `DeepBase.DB.Pool`, `DeepBase.LLM`, `DeepBase.LLM.Manager`, `DeepBase.Persistence.LLM.FireDAC` | Keep `DeepBase.DB.Pool`; replace `DeepBase.LLM` / `Manager` / `Persistence.LLM.FireDAC` with `DeepBase.LLM.Client`, `DeepBase.LLM.Service`, `DeepBase.LLM.Catalog` | Keep `DeepBase.DB.Pool` (`DeepBasePersistence.dpk`); decouple prompt/LLM management from legacy FireDAC tables onto `ILLMClient`/`ILLMAdmin` + external JSON catalog. |

## Verification Criteria for W6

1. Each repo builds cleanly against `DeepBaseLLM.dpk` (`rtl, DeepBaseCore, DeepBaseServices`) with zero dependency on `Indy*`, `dbrtl`, or `DeepBase.Persistence.LLM.FireDAC`.
2. Credentials bind strictly via `(EndpointId, CanonicalSchemeHostPort)` (`TLlmEndpointCredentialStore`) instead of unvalidated plaintext URL overrides.
3. Tool-call outputs are consumed explicitly as inert `TLlmToolCallSuggestion` records rather than legacy side-effect wrappers.
