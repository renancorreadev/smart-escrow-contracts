# Provas simbólicas (Halmos)

- Decisão: D167 (2026-12-13). Halmos no lugar do Mythril, que não conhece o opcode `MCOPY` (usado em 5 dos 6
  contratos) e não tem versão nova desde 2024; com ele, um caminho que passa por `MCOPY` termina como instrução
  inválida e o resultado pode ser um falso "nenhum problema".
- Ferramenta: [Halmos](https://github.com/a16z/halmos) 0.3.3 (a16z), Python 3.12, job `halmos` do CI.
- Onde: `test/symbolic/*.symbolic.t.sol`. As funções `check_` recebem parâmetros **simbólicos**: o solver considera
  todos os valores possíveis, e não uma amostra como o fuzz. O `forge test` ignora `check_`.
- Rodar: `halmos --match-contract Symbolic` (Python 3.11 ou superior). O sandbox do Andromeda é ARM e não instala o
  `z3-solver`; a execução oficial é a do CI.

## Propriedades

| Arquivo | Propriedade | Requisito |
| --- | --- | --- |
| `FeeMath` | taxa zero não cobra nada | D64 |
| `BrlToken` | nenhum chamador move BRL por `transfer`, `transferFrom` ou `approve`, com quaisquer argumentos | D76, I-C14 |
| `BrlToken` | só o escrow registrado emite | D82, T39 |
| `BrlToken` | depois de qualquer emissão e queima, `totalSupply` = saldo do escrow | I-C14 |
| `AuditAnchor` | a segunda âncora é aceita **se e somente se** a raiz não é vazia, a faixa começa em `lastToSeq + 1`, não é invertida e tem até `AUDIT_MAX_BATCH_SIZE` eventos; a primeira raiz nunca muda | D73, OPEN-32, I-O8 |
| `AuditAnchor` | nenhuma conta além do `AUDIT_ANCHOR` ancora | D96 |
| `IdentityRegistry` | `setKyc` aceita exatamente validades futuras, e `isVerified` é exatamente `validade > agora` em qualquer momento posterior | D72, D104 |
| `IdentityRegistry` | a pausa bloqueia o registro, mas não a revogação | D91 |
| `IdentityRegistry` | só o `KYC_REGISTRAR` escreve | D96 |
| `ReceivableNFT` | a cessão passa **se e somente se** o sistema não está pausado, a trava está desligada e o destino tem KYC, nas três rotas de transferência | D26, D60, D91, I-C7, I-C8 |
| `ReceivableNFT` | só o escrow do token o queima | D7 |
| `Escrow` | depois do prazo, qualquer conta reembolsa uma negociação `Active`, com ou sem BRL, pausado ou não, e todo o BRL é queimado | D55, I-C13, I-C16 |
| `Escrow` | uma negociação `Ready` liquida **se e somente se** a carência acabou | D133, I-C17 |
| `Escrow` | uma negociação liquidada (`Settled` ou `PaymentHeld`) nunca é revertida | D135, I-C18 |

## Propriedade que o Halmos não provou: conservação da taxa

"Para todo valor e toda taxa até o teto, a taxa é múltiplo de `CENT`, não passa do percentual exato, fica a menos de
um centavo dele, e `net + fee == amount`" estourou o tempo (300 s por asserção) nas duas formas testadas no CI:
- com a taxa simbólica (multiplicação não linear);
- com a taxa fixa em 1, 50 e 100 bps (só divisões por constantes de 256 bits).

**Resultado: TIMEOUT, não é prova.** A propriedade segue coberta por `testFuzz_Settle_FeeConservation` (1.000
execuções no perfil `ci`) e pelas invariantes do fluxo de valor. Ela é candidata a prova na Certora, que tem tratamento
próprio para aritmética não linear.

## Limites (o que "passou" quer dizer)

- **Modelo:** no `Escrow`, a factory (registro e pausa) e o registro de KYC são mocks cujo estado o teste define. O
  `BrlToken` e o `ReceivableNFT` são os reais. A criação pela factory real (assinaturas EIP-712) não entra:
  `ecrecover` simbólico não é tratável, e esse caminho é coberto pelos testes, pelo fuzz e pelo vetor fixo.
- **Estado de partida:** cada prova parte do estado montado no `setUp` (por exemplo, uma âncora 1–10 já gravada, uma
  negociação já criada). Sequências longas e aleatórias de chamadas são o papel das invariantes com handler do Forge.
- **Tempo do solver:** cada asserção tem até 300 s. Um `TIMEOUT` falha o job: não é tratado como prova.
- **Limites de valor** declarados com `vm.assume` em cada prova (por exemplo, valores até R$ 10^28 na `FeeMath`);
  acima deles, a propriedade não foi examinada.
