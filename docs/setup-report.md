# Relatório de configuração da base Foundry

Data: 2026-12-12. Decisões D138 e D139. Tudo foi rodado no sandbox `andromeda-sbx-smartescrow`.

## Versões fixadas

| Item | Versão | Por quê | Conferido em |
| --- | --- | --- | --- |
| Foundry (forge, cast, anvil) | **1.10.1** | a do sandbox; o CI usa a mesma | `forge --version` |
| solc | **0.8.39** | última da série 0.8; corrige os bugs médios recentes | `docs/bugs.json` do Solidity |
| `evm_version` | **osaka** | precompile P-256 para passkeys (OPEN-21); a rede de laboratório foi recriada em Osaka | `stack/besu/check-evm.sh`, `Toolchain.t.sol` |
| Pipeline | legado, otimizador ligado (200 runs), **via-IR desligado** | menos exposição ao bug do otimizador Yul | — |
| Otimizador Yul | **desligado** (`optimizer_details.yul = false`) | `UnusedStoreEliminatorStaleOverlap` (baixa), corrigido só no solc 0.9.1 | `docs/bugs.json` |
| forge-std | **v1.17.0** (`f3dae6e6…`) | tag estável | `git -C lib/forge-std describe` |
| OpenZeppelin Contracts | **v5.7.0** (`cab19933…`) | última estável; a 5.8 ainda é release candidate | `git -C lib/openzeppelin-contracts describe` |
| OpenZeppelin Contracts Upgradeable | **v5.7.0** (`14f52c54…`) | mesma versão da base | idem |
| EntryPoint (ERC-4337) | **v0.7.0** (a instalar na etapa do paymaster) | o módulo `4337/v0.3.0` do Safe só suporta a v0.7.0 | changelog do módulo |
| Módulos do Safe | `4337/v0.3.0`, `passkey/v0.2.1`, `recovery/v0.1.0` (a instalar na etapa do paymaster) | últimos releases | releases do `safe-global/safe-modules` |

Bugs conhecidos do solc 0.8.39 que ficam abertos:
- `UnusedStoreEliminatorStaleOverlap` (baixa): mitigado com o otimizador Yul desligado;
- `ABIDecodeStaticArrayMemoryAliasing` (muito baixa): só afeta o ABI coder v1, que não usamos.

## Estrutura

Monorepo (D140): os contratos são um projeto Foundry autocontido em `blockchain/contracts`, com `src` (contratos),
`test` (testes), `script` (deploy) e `lib/` (dependências como
submódulos do Git, fixadas por commit), `remappings.txt` explícito.

## Resultado dos gates

| Gate | Comando (`make`) | Resultado |
| --- | --- | --- |
| Formatação | `fmt-check` | PASS |
| Lint | `lint` | PASS, sem avisos |
| Build | `build` | PASS |
| Testes | `test` | **4/4 PASS** (`blockchain/contracts/test/toolchain/Toolchain.t.sol`) |
| Cobertura | `coverage` | N/A: ainda não há contrato de produto |
| Slither 0.11.6 | `slither` | 0 achados (37 contratos das dependências, 102 detectores; `lib/` e testes filtrados) |
| EVM da rede Besu | `besu-check` | PASS: `PUSH0`, `MCOPY` e P-256 aceita a assinatura válida e recusa a adulterada; o Anvil com `--hardfork osaka` também PASS |

## CI: summary e anotações

Cada job do `.github/workflows/ci.yml` publica uma seção no summary da execução, gerada por
`.github/scripts/ci_summary.py` (só biblioteca padrão do Python):
- **segredos:** regra, arquivo, linha e commit, nunca o valor;
- **SAST:** achados do semgrep;
- **diagramas e C4:** relatório de validação;
- **compose e shellcheck;**
- **simulador do banco e PoC do HSM;**
- **contratos:** formatação, lint, tamanhos contra o EIP-170 e o EIP-3860, testes com gás e contraexemplos de fuzz,
  cobertura por arquivo e Slither por impacto.

Os achados também viram anotações inline no pull request. O job `resumo do CI` consolida os 7 resultados numa
tabela.

Ajustes feitos ao montar o summary, todos conferidos no sandbox:
- `forge lint` saía com 0 mesmo com avisos; agora roda com `--deny warnings`;
- `build-info` velho derrubava o Slither (`Unknown file`); antes dele, o `out/build-info` é apagado e recompilado;
- relatório ausente ou inválido aparece como falha explícita, e nunca como "0 achados";
- Slither instalado com versão fixa no runner (a `slither-action` roda num container sem `forge`).

## O que os testes de regressão prendem

- `test_AccessManager_MinSetbackIsFiveDays` e `test_AccessManager_GrantDelayIncreaseWaitsMinSetback`: no
  OpenZeppelin v5.7.0, um `grantDelay` de 48 h configurado no deploy só passa a valer **5 dias** depois. É a
  premissa da D118 (a factory nasce pausada). Se uma versão nova mudar isso, o teste falha.
- `test_Evm_P256PrecompileAcceptsValidSignature` e `test_Evm_P256PrecompileRejectsTamperedKey`: a EVM dos testes
  tem o precompile P-256 (EIP-7951) que a verificação de passkeys usa.

## Rede Besu do laboratório (D138)

Recriada em 2026-12-12 com `stack/besu/rotate-network.sh`:
- chaves novas dos 4 validadores (P30);
- genesis com hard forks até Osaka;
- `static-nodes.json` com os enodes novos;
- `data-path` novo, porque a cadeia London antiga ficou no caminho anterior.

Resultado: o log mostra `milestones: [Osaka:0]`, os 4 nós produzem blocos e cada um tem 3 peers. O compose da rede
é do Andromeda e ainda passa o bootnode antigo do node-1, que agora é inválido e é ignorado: a conexão vem dos
static-nodes.
