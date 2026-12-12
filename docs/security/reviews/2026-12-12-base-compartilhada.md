# Revisão de segurança do diff: base compartilhada (smart-escrow-contracts#2)

| Item | Valor |
| --- | --- |
| Repositório e branch | `smart-escrow-contracts`, `feat/base-compartilhada` (a partir de `9be8746`) |
| Issue | #2 (marco M1 Fundação) |
| Método | `differential-review`, proporcional: código novo, sem versão anterior; triagem por risco e leitura de todos os arquivos |
| Revisor | Claude, numa etapa separada da implementação; aprovação humana no PR |
| Confiança | alta para o que está no diff; o comportamento depende das implementações das issues #3 a #9 |

## Triagem

| Arquivo | Risco | Motivo |
| --- | --- | --- |
| `src/libraries/Roles.sol` | **médio** | um id errado dá ou tira permissão em todos os contratos, no backend e no signer |
| `src/types/EscrowTypes.sol` | **médio** | a ordem dos enums é ABI; reordenar muda o significado de estados já indexados |
| `src/interfaces/*.sol` (6) | médio | definem a ABI que o backend e o indexer consomem (ADR 0022) |
| `src/libraries/Constants.sol` | médio | taxa, prazos e carência aprovados (D54, D60, D65, D69, D133) |
| `test/mocks/*.sol`, `test/utils/BaseTest.sol` | baixo | só testes; setters sem controle de acesso por desenho |
| `test/unit/base/*.t.sol` | baixo | testes |

Nenhum arquivo de `src/` gera bytecode com estado: as bibliotecas só têm constantes `internal`, e as interfaces não
têm implementação. Não há chamada externa, transferência de valor nem controle de acesso executável neste PR.

## Achados

| Id | Severidade | Achado | Destino |
| --- | --- | --- | --- |
| B-01 | Baixa | `IIdentityRegistry.setKyc(address, uint64 validUntil)`: o parâmetro sombreava a função `validUntil(address)` (Slither `shadowing-local`). Numa implementação, `validUntil` dentro de `setKyc` passaria a ser o parâmetro, e não a leitura do storage | **corrigido**: o parâmetro virou `expiry`; o seletor não muda |
| B-02 | Informativa | `InvalidAmount(uint256)` existe na factory e no `BrlToken`, e `NotEscrow(address)` no `BrlToken` e no `ReceivableNFT`, com o mesmo seletor. O backend precisa decodificar o erro pelo endereço de origem, e não só pelo seletor | catálogo de erros do backend (etapa do backend) |
| B-03 | Informativa | `IBrlToken is IERC20` expõe `transfer`, `transferFrom` e `approve` na ABI. A segurança depende de a implementação reverter com `TransferDisabled` em todas as rotas, inclusive no `_update` | testes `test_RevertWhen_BrlTransfer` e `test_RevertWhen_BrlApprove` na issue #5 |
| B-04 | Informativa | `IEscrowFactory.paused()` e `PausableUpgradeable.paused()` terão de ser reconciliadas com `override` explícito na factory. Não é risco, mas a pausa global (D68) depende dessa função responder certo para todos os satélites | issue #7 |
| B-05 | Informativa | O teste de fuzz da taxa só prova `fee <= amount`. A conservação exata (`net + fee == amount`, `fee` múltiplo de `CENT`) depende do arredondamento do `settle` | `testFuzz_Settle_FeeConservation` na issue #8 |
| B-06 | Informativa | `Roles.ADMIN_ROLE == 0` é o admin do `AccessManager`, e qualquer função ligada ao `PUBLIC_ROLE` (`type(uint64).max`) fica aberta a todos. O deploy precisa conferir que nenhuma função restrita ficou no `PUBLIC_ROLE` | `test_Deploy_BootstrapRenounced` e verificação pós-deploy na issue #12 |

## Divergências do LLD (refinamentos da ABI)

Nenhuma muda regra de negócio. Todas são leituras previstas no catálogo de storage, ou ajustes de tipo:

- **Views novas na factory, do catálogo de storage:** `groupCount()`, `deliveryAssets(address)` e
  `totalPausedDuration()` (D94).
- **Views novas no `Escrow`:**
  - `FACTORY()` (PROP-36);
  - `termsCommitment()`;
  - `dispute()`, que devolve `openedAt`, `openedBy` e `reasonCommitment`;
  - `arbitrationEndsAt()` (D94);
  - `deliveryReturnPending()` (D99).
- **`VERSION()` como `view`, e não `pure`:** uma constante pública implementa a função da interface com
  mutabilidade `view`.
- **`ReceivableNFT.mint(address)` devolve o `tokenId`.**

Registradas na D158 do [smart-escrow](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/README.md). A ABI só congela na versão que fecha o M3; até lá, mudar uma
interface é um PR revisado como este.

## Cobertura e gates (sandbox)

| Gate | Resultado |
| --- | --- |
| `forge fmt --check` | PASS |
| `forge lint --deny warnings` | PASS |
| `forge build` | PASS, sem avisos |
| `forge test` e `FOUNDRY_PROFILE=ci forge test` | 25 passaram, 0 falharam |
| `forge coverage` | 100% de linhas, statements e funções nos arquivos com código (`src/` não tem código executável) |
| `slither --fail-low` | PASS; restam 3 avisos informativos de nomenclatura (`FACTORY`, `VERSION`, `MAX_FEE_BPS`, que espelham constantes, como no catálogo) |

## Limites desta revisão

Interfaces não provam comportamento. Os riscos reais (emissão sem lastro, cessão sem KYC, reentrância na
liquidação) só podem ser revisados com as implementações, nas issues #3 a #9, e na auditoria do M3 (#11).
