# Documentação dos contratos

Tudo que é específico dos smart contracts mora aqui, ao lado do código (D164). Assim, uma entrega é um PR só, com
código, testes, LLD e revisão de segurança. A arquitetura do sistema (C4, ADRs, decisões D, threat model,
sequências) continua no [smart-escrow](https://github.com/renancorreadev/smart-escrow/tree/main/docs/architecture).

| Pasta | Conteúdo |
| --- | --- |
| [`lld/`](lld/README.md) | Low-Level Design: inventário, decisões em aberto, catálogos (funções, storage, eventos, erros, acesso, transições, rastreabilidade) e um fluxo por função |
| [`security/reviews/`](security/reviews/) | revisão de segurança do diff de cada entrega |
| [`setup-report.md`](setup-report.md) | toolchain (solc, EVM, OpenZeppelin, Foundry), com versões e motivos |

## Regras

- **Mudou o comportamento de uma função?** O fluxo e o catálogo do LLD mudam no **mesmo PR** do código.
- **Divergência entre o LLD e o código:** o LLD é corrigido no PR, com o motivo. Se for decisão de sistema (afeta
  outros serviços, governança ou um ADR), ela vira uma D no smart-escrow.
- **Diagramas:** validados no CI pelo job `documentacao`, com o mesmo validador local do smart-escrow, sem serviço
  externo.
- **Idioma:** documentação em português; código e comentários em inglês (D160).
