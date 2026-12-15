# MergeMate 0.6.0 · Interfaces locais

## Antes de começar

O app continua usando a conta do GitHub CLI e inicia em **Agora → Eu**. As opções de serviços adicionais são desligadas por padrão. Em Preferências, configure previamente o monitoramento de PRs que pediram sua revisão. Não use o escopo Equipe ao compartilhar a tela. A demo tem dados inventados.

No diretório do projeto, execute `bash build.sh` e use o binário em `build/bin/mergemate`. Na distribuição em ZIP, ele também existe dentro do app em `Contents/Helpers/mergemate`. Os exemplos abaixo usam o binário do projeto.

```sh
export PATH="$PWD/build/bin:$PATH"
mergemate status --demo
mergemate inbox --demo --json
mergemate context 1042 --demo
mergemate failures --demo
mergemate agents --demo
mergemate deployments --demo
mergemate watch --demo
```

Para dados reais, remova `--demo` e use `--repo OWNER/REPO`. Repita o parâmetro para outros projetos. Comandos de terminal podem ler a lista salva pelo app no macOS. Se um número de PR é ambíguo, selecione um único projeto. O filtro padrão é autoria própria. `--team` permite resultados de toda a equipe nos projetos selecionados. `--deploy` ativa entregas. `watch` repete a leitura a cada 31 segundos após o ciclo. A CLI usa três dias e não replica as preferências pessoais de adiamento, favoritos e notificações do painel.

## MCP via stdio

Configure o cliente com um caminho absoluto. Teste primeiro em demo.

```json
{
  "mcpServers": {
    "mergemate": {
      "command": "/absolute/path/to/mergemate",
      "args": ["mcp", "--demo"]
    }
  }
}
```

Para uso real, substitua os argumentos por `["mcp","--repo","OWNER/REPO"]`. O servidor exige uma lista explícita. As flags `--deploy`, `--team` e `--agents` ampliam os dados disponíveis ao cliente. Não há porta TCP. As ferramentas de leitura são status, inbox, failures, context, deployments, agents e changes. Em context, forneça number inteiro e opcionalmente repo. A primeira consulta changes estabelece a referência na sessão e as seguintes informam IDs alterados e removidos. Cache de 30 segundos. Fechar o processo apaga a referência.

Um cliente pode enviar resultados a um modelo externo conforme a configuração dele. Confirme os projetos permitidos antes de ativar. A interface não aprova, comenta, reexecuta ou altera conteúdo no GitHub. O comando local report não está disponível via MCP.

## Agentes e eventos de CI

Na aba Pull Requests, escolha **Seguir** para associar manualmente um PR a um agente. Essa associação acompanha o PR enquanto ele estiver entre os abertos carregados. Ela não significa que o app tenha lido a sessão do agente.

Para eventos de uma ferramenta local, habilite **Ler eventos de agentes locais**. O comando abaixo escreve um registro local em `~/.mergemate/events` e substitui o estado anterior para o mesmo par agente/tarefa. Escolha um ID único por projeto. Não coloque segredos no nome da tarefa.

```sh
mergemate report OWNER/REPO Codex tarefa-123 running 1042
mergemate report OWNER/REPO Codex tarefa-123 needs_input 1042
mergemate report OWNER/REPO Codex tarefa-123 done 1042
mergemate agents --agents --repo OWNER/REPO
mergemate report OWNER/REPO Codex tarefa-123 closed 1042
```

O PR é opcional. Estados válidos são running, needs_input, failed, done e closed. O app lê até 500 arquivos locais de menos de 8 KiB por ciclo. Eventos fechados ficam ocultos. Para remover registros da integração, apague os arquivos correspondentes nessa pasta. O botão de apagar preferências não apaga os arquivos de outras ferramentas.

O adaptador Python recebe no stdin um JSON de uma automação local já autorizada. Ele ignora o restante do payload, não abre servidor e não procura credenciais. Teste com `--dry-run` antes de automatizar.

```sh
echo '{"workflow":{"status":"failed"}}' | python3 scripts/adapter.py CircleCI OWNER/REPO ci-123 --pr 1042 --dry-run
```

| Origem | Campo que o exemplo interpreta |
|---|---|
| GitLab | object_attributes.status |
| CircleCI | workflow.status |
| Jenkins | build.status |
| Azure | resource.result |
| Vercel | type |
| Sentry | action |
| Linear | data.state.type |
| Jira | issue.fields.status.statusCategory.key |
| Claude | hook_event_name |
| Codex | type |

Estes são adaptadores de formato, não clientes das APIs desses serviços. Esquemas variam por produto e versão. Use um processo confiável no mesmo computador para normalizar o evento e selecionar o projeto. A origem precisa validar o evento antes de entregá-lo ao adaptador. Não exponha o script diretamente à internet. Eventos recebidos dessa forma aparecem em Agentes. Checks que serviços externos publicam no GitHub aparecem no PR. Para Entregas, o provedor precisa publicar GitHub Deployments.

## Regras e privacidade

As regras manuais são avaliadas de cima para baixo. Uma regra pode destacar, silenciar ou notificar uma mudança pessoal. A opção de alerta por decisão substitui os alertas individuais em Companion. Salve as preferências para solicitar autorização de notificações. Focus privilegia decisões, Silent suprime interrupções, Productivity resume mudanças em meia hora e Away acumula até a volta. O escudo de apresentação é independente. O botão de reunião pausa por uma hora. Adiar vale pela mesma revisão e evidências. Mudar o SHA ou o bloqueio pode fazer o cartão voltar antes do prazo.

Preparar contexto exibe evidências estruturadas. O botão de copiar ou exportar confere o HEAD de PRs reais. Um arquivo Markdown só é salvo no local escolhido pelo usuário. O contexto contém identificadores, URL, SHA e nomes de checks. Não inclui diff, corpo de PR, comentários ou logs. Revise antes de compartilhar. Explicar usa o modelo do sistema quando compatível com Apple Intelligence ou um modelo escolhido entre os instalados no Ollama local. O botão Ollama consulta o catálogo de loopback. Só o botão Explicar envia a prévia ao modelo selecionado. Use um servidor local confiável. A resposta é uma hipótese sem autoridade sobre o estado do merge.

## Estados e limitações

- A [API de checks do GitHub](https://docs.github.com/en/graphql/reference/checks) retorna a obrigatoriedade por PR. O monitor compara o SHA, lê até 100 contextos e usa também o estado do merge. Uma resposta parcial não confirma prontidão. Aprovação de outra pessoa e checks opcionais podem ser úteis sem serem bloqueios. Revisão pendente não prova que seja o único requisito.
- A indicação de possível instabilidade exige uma falha seguida de sucesso em execuções distintas do mesmo workflow e SHA. Ela não identifica a causa. Lembretes de revisão usam tempo desde a atualização do PR como aproximação.
- Entregas usa os 30 deployments mais recentes por projeto. **Eu** exige um único PR associado com SHA de merge idêntico entre os cinco candidatos retornados. Em Equipe, confira os eventos sem associação. O nome de ambiente vem do provedor. O estado mais recente de cada deployment pode mudar. Ausência de registro não comprova sucesso.
- Importe uma skin pelo menu de preferências. Veja [Nebula](skins/nebula.json). São aceitos apenas um nome e duas cores RGB hexadecimais sem #.
