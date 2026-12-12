# smart-escrow-contracts

Contratos Solidity do Smart Escrow: escrow tokenizado para banco, com pagamento por Pix, token BRL restrito,
recebível em ERC-721 e liquidação DvP. Repositório do meta-repo
[smart-escrow](https://github.com/renancorreadev/smart-escrow), onde ficam a arquitetura do sistema, os ADRs e as
decisões.

## Documentação

Tudo que é específico dos contratos fica aqui, em [`docs/`](docs/README.md) (D164):
- o LLD, com um fluxo por função e os catálogos;
- as revisões de segurança de cada entrega;
- o relatório da toolchain.

## Toolchain

Foundry 1.10.1, solc 0.8.39 (pipeline legado, otimizador Yul desligado), EVM Osaka, OpenZeppelin 5.7.0 e
forge-std 1.17.0. As dependências são submódulos em `lib/`, fixados por tag. Os motivos estão em
[`docs/setup-report.md`](docs/setup-report.md).

```bash
git clone --recurse-submodules https://github.com/renancorreadev/smart-escrow-contracts
forge build && forge test
forge fmt --check && forge lint --deny warnings
rm -rf out/build-info && forge build --build-info --force && slither . --ignore-compile --fail-low
```

## Esteira

O CI (`.github/workflows/ci.yml`) chama os workflows reutilizáveis do `smart-escrow`, fixados por SHA:
- segurança: gitleaks no histórico e semgrep;
- contratos: fmt, lint, build com tamanhos, testes, cobertura e Slither;
- documentação: validação dos diagramas de `docs/`.

O summary de cada execução mostra o resultado de cada gate, e os achados aparecem no diff do pull request. A
`main` é protegida: pull request aprovado pelo outro code owner e checks verdes.

## Fluxo

Trunk-based com squash; título do PR em Conventional Commits (`feat(escrow): …`, `fix(abi)!: …`), conferido no
CI. A versão (`vX.Y.Z`) e o `CHANGELOG.md` saem do release-please. Detalhes em
`docs/engineering/git-workflow.md` do `smart-escrow` (ADR 0023).

## ABI para os serviços

Os serviços não leem este repositório. A cada tag `vX.Y.Z`, o CI publica no registro de pacotes:
- o ABI versionado: ABIs, seletores, eventos e erros;
- os endereços por rede.

Mudança incompatível de ABI é versão major (D143, ADR 0022).
