# LLD dos smart contracts

> Status: **DRAFT**. Design de baixo nível antes da implementação: nada aqui é código Solidity. Os fluxos são
> **prescritivos** (como cada função deve se comportar). O CFG extraído do código depois (Slither) será a evidência
> **descritiva** do que foi implementado.

## Etapas

| Etapa | Artefato | Status |
| --- | --- | --- |
| 1. Inventário e dependências | `contract-inventory.md`, `contract-dependencies.mmd` | DRAFT |
| 2. Decisões antes das funções | `decisions-open.md` | resolvidas D62–D110; abertos OPEN-01 e OPEN-21 e a versão do `EntryPoint` (etapa de configuração) |
| 3. Catálogos | `catalogs/`: funções, storage, constantes, eventos, erros, acesso, transições, chamadas e rastreabilidade | PROPOSED |
| 4. Fluxos por função | `flows/` (24 diagramas, 22 especificações) | PROPOSED; **todos os contratos próprios cobertos**, inclusive o `EscrowPaymaster` |
| 5. Rastreabilidade | `catalogs/traceability.md` | PROPOSED |
| 6. Cobertura e validação | `validation/coverage-report.md` | concluído em 2026-12-12: 38 PASS, 0 FAIL; ordem de implementação definida |

## Ordem planejada dos fluxos

1. Deploy, inicialização e governança básica (topologia completa, papéis, beacon, proxies).
2. `EscrowFactory.createEscrow` (voucher, CREATE2, inicialização atômica, registro).
3. Fluxos de valor no `Escrow`: `deposit`, `attest`, `settle`, `releaseHeldPayment`.
4. Caminhos excepcionais: `openDispute`, `resolveDispute`, `refund`, pausa, KYC revogado, upgrade.
5. `ReceivableNFT` (todas as rotas de transferência), `IdentityRegistry`, `AuditAnchor`.

## Como ler um fluxo

Prefixos de nó: `A` início, `M` modificador, `C` condição, `S` leitura e cálculo, `E` escrita, `I` chamada, `V`
evento, `R` revert, `Z`/`F` fim. Cores: amarelo = decisão, azul = leitura, roxo = storage, laranja = externo, verde
= evento/sucesso, vermelho = falha, cinza = modificador. O prefixo textual vale mais que a cor.

## Referências

Este LLD mora no `smart-escrow-contracts`, ao lado do código (D164). A arquitetura do sistema continua no
[smart-escrow](https://github.com/renancorreadev/smart-escrow/tree/main/docs/architecture):

- [decisões D e pendências](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/README.md);
- [ADRs](https://github.com/renancorreadev/smart-escrow/tree/main/docs/architecture/adr);
- [estados](https://github.com/renancorreadev/smart-escrow/tree/main/docs/architecture/uml/state) e
  [sequências](https://github.com/renancorreadev/smart-escrow/tree/main/docs/architecture/uml/sequence);
- [invariantes](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/security/invariants.md) e
  [ameaças](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/security/threat-model.md);
- [glossário](https://github.com/renancorreadev/smart-escrow/blob/main/docs/architecture/glossary.md).

Revisões de segurança de cada entrega: `../security/reviews/`. Toolchain: `../setup-report.md`.
