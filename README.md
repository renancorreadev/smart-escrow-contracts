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
- documentação: validação dos diagramas de `docs/`;
- ABI: compatibilidade com a última release (só em pull request).

Os resultados ficam no **Summary** de cada execução (Actions → execução → Summary), em tabelas por gate; o log do
passo só mostra detalhes quando algo falha. Os achados aparecem no diff do pull request. A `main` é protegida: pull
request aprovado pelo outro code owner e checks verdes.

## Fluxo e versões

Trunk-based com squash; título do PR em Conventional Commits (`feat(escrow): …`, `fix(abi)!: …`), conferido no
CI. Detalhes em `docs/engineering/git-workflow.md` do `smart-escrow` (ADR 0023).

**Release direto pela esteira** (`.github/workflows/release.yml`, D165). A cada merge na `main`,
`scripts/release/release.py` lê os títulos desde a última tag:

| Título | Antes da 1.0.0 | A partir da 1.0.0 |
| --- | --- | --- |
| `fix(...)` | `0.4.0` → `0.4.1` | `1.4.0` → `1.4.1` |
| `feat(...)` | `0.4.1` → `0.5.0` | `1.4.1` → `1.5.0` |
| `feat(...)!` ou `BREAKING CHANGE:` no corpo | `0.5.0` → `0.6.0` | `1.5.0` → `2.0.0` |
| `docs`, `chore`, `ci`, `test`, `refactor` | sem release | sem release |

Com versão nova, o mesmo job publica o pacote de ABIs, atesta a proveniência e cria a tag e a Release no GitHub, com
as notas agrupadas (funcionalidades, correções, mudanças incompatíveis).

## ABI para os serviços

Os serviços não leem este repositório: consomem o pacote publicado em cada release no GitHub Packages (ADR 0022).

| Registro | Coordenada | Conteúdo |
| --- | --- | --- |
| npm | `@renancorreadev/smart-escrow-contracts-abi` | `abi/<Contrato>.json` (ABI, seletores de funções, tópicos de eventos, seletores de erros), `abi/raw/<Contrato>.abi` (só o array, entrada de geradores como Web3j e abigen), `index.js` e `index.d.ts` com os ABIs tipados para viem, `manifest.json` com versão e commit |
| Maven | `br.com.smartescrow:contracts-abi` | os mesmos JSON e `.abi` em `smartescrow/abi/` no classpath |
| Maven | `br.com.smartescrow:contracts-java` | **wrappers Web3j prontos** (D166): uma classe por contrato no pacote `br.com.smartescrow.contracts`, com métodos, eventos e structs tipados; Web3j 6.1.0, Java 21; jar de fontes junto |

Uso dos wrappers num serviço Java:

```xml
<dependency>
  <groupId>br.com.smartescrow</groupId>
  <artifactId>contracts-java</artifactId>
  <version>0.2.0</version>
</dependency>
```

```java
import br.com.smartescrow.contracts.Escrow;

Escrow escrow = Escrow.load(escrowAddress, web3j, transactionManager, gasProvider);
BigInteger releaseAt = escrow.settlementReleaseAt().send();
```

O serviço usa a versão do Web3j que vem com o pacote: trocar a versão do Web3j é uma decisão da esteira, anunciada
nas notas da release.

```bash
# npm (ferramentas TypeScript): o GitHub Packages exige autenticação até para leitura
echo "@renancorreadev:registry=https://npm.pkg.github.com" >> .npmrc
npm install @renancorreadev/smart-escrow-contracts-abi@latest   # sempre a última
npm install @renancorreadev/smart-escrow-contracts-abi@0.1.0    # versão fixa
```

```typescript
import { EscrowAbi } from "@renancorreadev/smart-escrow-contracts-abi";
```

Serviços em produção fixam a versão exata; `@latest` serve para ferramentas e ambientes de desenvolvimento. Mudança
incompatível de ABI precisa vir declarada no título do PR (`!`): o job `abi` do CI compara o ABI do PR com o da
última release e falha se a quebra não estiver declarada. Os endereços por rede (`deployments-<chainId>`) entram com
o deploy (#12).
