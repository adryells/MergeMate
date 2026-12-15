# MergeMate

![Demonstração com dados fictícios](docs/demo.gif)

Acompanhe seus PRs e execuções do GitHub Actions no macOS 14 ou superior. Use o painel completo, o resumo flutuante, o robô ou apenas o ícone da barra de menus.

## Instalar

Com Xcode, Swift 5.10 ou superior e GitHub CLI disponíveis, execute na pasta do projeto

```sh
bash build.sh
open build/MergeMate.app --args --demo
```

A demonstração usa projetos fictícios e funciona sem autenticação. Para conectar sua conta, saia da demo, use `gh auth login -h github.com` se necessário e cole links ou nomes no formato OWNER/REPO. Salve. Para iniciar com o macOS, mova a cópia para Aplicativos antes de habilitar a opção.

## O que mudou na 0.6.0

Abra **Agora** para ver bloqueios, riscos e PRs prontos. **Por que apareceu?** explica o escopo. Clique em **Preparar contexto** para conferir as evidências e copiar ou abrir um Markdown no editor. A explicação opcional roda com Apple Intelligence compatível ou com um modelo do Ollama escolhido por você. O painel não envia código ou logs. Use ⌘K para navegar.

![Fila de decisões com dados fictícios](docs/now.png)

Em **Entregas**, habilite GitHub Deployments. Use **Equipe** para ver também ambientes sem autoria confirmada. Na aba de PRs, escolha **Seguir** para levar uma tarefa a **Agentes**. Em **Insights**, compare a CI de cada projeto. Nas preferências você pode criar regras, adiar interrupções e importar skins.

Consulte o [guia da CLI, MCP, agentes e integrações](docs/INTEGRATIONS.md) e o [roteiro de testes](docs/PILOT.md).

## Usar

- **Eu** exige autoria original da execução ou do PR. Pedidos de revisão têm filtro próprio. A cada abertura o filtro pessoal volta a ser o padrão.
- Em **Actions**, escolha 24 horas, 3, 7 ou 30 dias ou datas locais inclusivas. A data considerada é a criação. O gráfico acompanha os filtros. A taxa divide os sucessos pela soma de sucessos e falhas. A duração inclui fila e usa a última atualização como aproximação.
- Em **Pull Requests**, falhas e cancelamentos aparecem diretamente no cartão. Clique no check para abrir o GitHub. O número do PR não tem separador de milhar.
- O **robô** pode ser arrastado, ocultado e personalizado. Clique para abrir o painel. Voz, sons, notificações e atalhos são opcionais. Ative ⌃⌥M para alternar o painel e ⌃⌥R para atualizar. O ícone de janelas restaura o resumo flutuante.
- O **escudo** oculta dados e silencia novos alertas durante apresentações. Use a demo para imagens públicas.
- Aparência e opções do robô são aplicadas imediatamente. Salve mudanças de projetos, intervalo, login e notificações. Para limpar preferências e estados registrados, use **Apagar configuração e histórico**. Isso preserva a sessão do gh.

## Limites

O app usa o GitHub.com via gh em modo de leitura. Não há telemetria. A janela padrão é de 3 dias. O histórico é consultado no GitHub, com cache em memória. Execuções antigas fora do período podem ficar de fora. O resumo também consulta as últimas 24 horas. Cada projeto carrega 30 PRs gerais, até 30 pessoais adicionais e até 30 pedidos de revisão se habilitados. Os jobs detalhados priorizam quatro execuções pessoais por ciclo. Dados ausentes não significam aprovação. A decisão final de merge é do GitHub.

Consulte o [guia de distribuição](docs/RELEASE.md), a [política de privacidade](SECURITY.md) e a [licença MIT](LICENSE).
