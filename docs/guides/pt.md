# Guia do usuário do Winvela

**Winvela 0.28.4** | macOS 14+ | Apple silicon

[Todos os idiomas](../../README.md#user-guides) | [RDP](#conectar-a-um-pc) | [VPN](#vpn) | [VNC](#vnc) | [SSH / SFTP](#ssh-e-sftp) | [Assistência remota](#assistência-remota) | [MCP + Codex](#winvela-mcp)

## Conectar a um PC

1. Pressione **⌘N**. Digite o nome ou o endereço IP do computador, a porta (geralmente 3389) e o nome de usuário do Windows. Se necessário, use `DOMAIN\user`.
2. Digite a senha do Windows. Se quiser que o Winvela a memorize neste Mac, ative **Salvar credenciais nas Chaves**. Salve o perfil com **⌘S**.
3. Clique em **Conectar**. O macOS pode pedir acesso à rede local. Se aparecer a janela **Verifique o certificado**, confirme a impressão digital SHA-256 com o proprietário ou administrador do PC por um canal confiável. Cancele se não conseguir confirmá-la.
4. **Conectar uma vez** mantém a impressão digital salva. **Lembrar e conectar** salva a impressão verificada para todos os perfis com o mesmo endereço e porta. Se ela mudar, verifique a nova antes de aceitá-la. Para remover o registro, clique com o botão direito no PC e escolha **Esquecer certificado**.

Use **Importar** para selecionar conexões do Windows App ou arquivos `.rdp`. Você também pode arrastar os arquivos para o formulário. Confira os endereços e as contas antes de salvar. O Winvela descarta as senhas e ignora perfis do RemoteApp e do RD Gateway. Se a exportação do Windows App estiver indisponível, use arquivos `.rdp`.

## VPN

**Ajustes** (⌘,) → **Perfis VPN** → **VPN…** → **Importar…**

Importe um arquivo `.conf` confiável do WireGuard ou AmneziaWG ou um `.ovpn` do OpenVPN. O Winvela o salva nas Chaves e só o usa nas conexões escolhidas.

No OpenVPN, use um perfil com certificados e chaves incorporados. Se ele contiver `auth-user-pass`, informe suas credenciais da VPN ao importar.

Dê um nome ao perfil, salve-o e teste a conexão. Na ficha do PC, escolha a VPN e pressione **⌘S**. O túnel é fechado com a última sessão.

Use o IP interno do PC ou um nome resolvido pelo DNS da VPN. `AllowedIPs` se aplica apenas ao WireGuard e ao AmneziaWG. Se a VPN falhar, o Winvela não se conectará diretamente.

## Assistência remota

**Arquivo → Verificar convite do Windows…**

`.msrcIncident` (v2) — Digite a senha do convite. O Winvela verifica o arquivo neste Mac sem se conectar ao PC nem salvar a senha.

**Solicitar visualização** (SHA-2) — Recurso experimental. Escolha um endereço em uma rede confiável ou VPN. A tela aparecerá após a aprovação do usuário do Windows. Clique em **Solicitar controle** e aguarde uma autorização separada do usuário do Windows. Pressione **Esc** para voltar ao modo de visualização.

Se o usuário do Windows recusar ou revogar o controle, você poderá continuar vendo a tela. Se não houver resposta em 60 segundos, reconecte-se para tentar de novo. Feche a janela para encerrar. A assistência remota não compartilha área de transferência, arquivos, áudio ou microfone.

## VNC

**⌘N** → **Protocolo** → **VNC**

Escolha **VNC** e digite o endereço do servidor, a porta (geralmente 5900) e a senha VNC. Digite de 1 a 8 caracteres ASCII imprimíveis.

O servidor define a resolução. Áudio, área de transferência compartilhada e configurações de tela do Windows só estão disponíveis com RDP.

Uma conexão VNC direta não criptografa a sessão. Use uma rede confiável ou VPN e uma senha exclusiva para o VNC.

Primeiro, conecte-se ao mesmo computador via SSH. Verifique e salve a chave do servidor. Em **Túnel SSH**, selecione um perfil SSH com senha salva ou uma chave privada sem frase secreta. Configure o servidor VNC para aceitar apenas conexões locais. O Winvela acessa a porta VNC de `127.0.0.1` via SSH. Se o túnel falhar, o Winvela não tenta uma conexão direta.

## SSH e SFTP

Pressione **⌘N** e escolha **SSH** para usar o terminal integrado ou **SFTP** para navegar pelos arquivos. Crie um perfil para cada protocolo. Digite o endereço do servidor, a porta (geralmente 22) e o nome de usuário. Escolha o método em **Autenticação**.

- **Senha** é a opção padrão. Digite a senha do servidor. Se você ativar **Salvar credenciais nas Chaves**, o Winvela salvará as senhas de SSH e SFTP separadamente.
- Para usar uma chave, selecione **Chave privada** e clique em **Escolher chave…**. Abra o arquivo de chave privada, geralmente na pasta oculta `~/.ssh`. O arquivo `.pub` contém a chave pública. Se a chave privada for criptografada, digite a frase secreta a cada conexão. O perfil salva apenas o caminho da chave. O Winvela não armazena a frase secreta.

Clique em **Conectar**. Confirme a impressão digital SHA-256 da chave do servidor com o administrador por um canal confiável. Escolha **Lembrar e conectar** para confiar na chave para SSH e SFTP no mesmo endereço e na mesma porta. Se a chave mudar, verifique a nova impressão digital antes de aceitá-la. Em caso de dúvida, cancele a conexão.

No terminal **SSH**, o Winvela aguarda o servidor exibir o primeiro caractere de cada linha e mostra os seguintes imediatamente. Programas remotos podem ocultar a digitação sem aviso. Antes de digitar dados confidenciais, desative a pré-visualização com o botão do teclado na barra de ferramentas. O ajuste vale para a sessão atual.

Em **SFTP**, clique duas vezes em uma pasta para abri-la ou pressione **⌘↑** para subir um nível. Clique em **Enviar** para escolher arquivos e pastas do Mac e enviá-los à pasta aberta no servidor. Para baixar, selecione os itens no servidor, clique em **Baixar** e escolha uma pasta no Mac. Mantenha **⌘** pressionada para selecionar itens avulsos ou **Shift** para selecionar um intervalo.

Nos dois sentidos, a transferência inclui todas as subpastas, mesmo as vazias. Exclua links simbólicos e arquivos especiais da seleção. Escolha um destino sem itens com os mesmos nomes. O Winvela não substitui dados existentes. Você pode acompanhar a velocidade e o tempo restante ou cancelar a transferência.

## Trabalhar com várias áreas de trabalho

Clique no botão flutuante para exibir a barra de ferramentas. Arraste o botão para reposicioná-lo. O ícone da barra lateral mostra as sessões e conexões. Clique em **Ocultar** ou fixe a barra para reservar espaço acima da área de trabalho.

Ative **Abrir em janela separada** para restaurar o tamanho e a posição da janela deste PC nas próximas conexões. Você pode mover uma sessão entre janelas sem se reconectar. Ao fechar uma janela separada, a conexão permanece na lista de sessões. Clique em **Desconectar** para encerrá-la. Sair do Winvela encerra todas as conexões.

| Atalho | Ação |
| --- | --- |
| ⌘N | Novo computador |
| ⌘⇧N | Nova pasta |
| ⌘O | Importar arquivos .rdp |
| ⌘S | Salvar |
| ⌘1 | Voltar a **Conexões** |
| ⌘F | Buscar no terminal SSH ou entre os PCs salvos. Em RDP e VNC, enviar Ctrl+F |
| ⌘, | Abrir os ajustes de idioma, área de transferência, atualizações e MCP |
| ⌘⇧B | Fixar ou ocultar a barra em RDP e VNC. Mostrar ou ocultar a barra em SSH e SFTP |
| ⌘↑ | SFTP — Pasta superior |
| ⌘↓ / ↩ | Na lista SFTP, abrir a pasta selecionada ou iniciar o download |
| ⌘R | Atualizar a lista SFTP |
| ⌃⌘F | Entrar ou sair da tela cheia |

Use **Win** e **Ctrl Alt Del** na barra para enviar esses comandos ao Windows. Clique no ícone de teclado na barra de ferramentas. Escolha **Layout do Mac** para digitar como no Mac ou **Layout do PC** para que o Windows interprete as teclas pressionadas de acordo com o próprio layout. Uma marca de seleção indica o modo ativo.

## Ajustar a tela e a rede

**Ajustar à janela** solicita as dimensões disponíveis em pixels, considerando a escala Retina. Enquanto você redimensiona a janela, o Winvela ajusta a imagem. Em seguida, solicita a nova resolução se o servidor oferecer suporte a Display Control. Com resolução fixa ou sem esse recurso, a imagem mantém as proporções e pode apresentar bordas.

**Escala do Windows** ajusta o tamanho do texto e dos controles separadamente. Por exemplo, 150% corresponde a 144 DPI. Salve o perfil e reconecte-se.

**Automático (TCP + UDP)** solicita UDP junto com TCP. A barra mostra os protocolos negociados. As políticas do servidor ou as condições da rede podem limitar a conexão a TCP. Para comparar, escolha **Apenas TCP**, reconecte-se e repita a tarefa com a mesma resolução. O RTT mede o tempo de ida e volta pela rede. A latência total entre pressionar uma tecla e ver o próximo quadro inclui outras etapas.

## Copiar texto, imagens e arquivos

A opção **Área de transferência compartilhada** vem ativada. Pressione **⌘,** para desativá-la ou consultar o estado do canal na sessão ativa. O PC remoto pode permitir texto e bloquear arquivos.

- **Do Mac para o Windows** — Copie o conteúdo no Mac, selecione o destino remoto e pressione **⌘V** ou **Ctrl+V**. Copie os arquivos no Finder e cole em uma pasta no Explorador de Arquivos.
- **Do Windows para o Mac** — Copie na sessão ativa e cole no Mac com **⌘V**. Para arquivos e pastas, escolha **Copiar** no Explorador ou pressione **Ctrl+C**. Aguarde a mensagem “**Arquivos prontos**” antes de colar no Finder. Até lá, a área de transferência pode conter o item anterior. Se o menu de contexto não iniciar a transferência, tente **Ctrl+C**.

O indicador mostra a velocidade e o tempo restante estimado. Trocar de sessão, abrir os ajustes, desativar o compartilhamento ou copiar outro item pode cancelar o download. Reserve espaço para os arquivos temporários e a cópia no destino. A transferência de arquivos de 4 GiB ou mais requer suporte do servidor. Cada caminho relativo pode ter até 259 unidades de código UTF-16. Links simbólicos, arquivos especiais e caminhos duplicados não são aceitos.

## Ativar o som ou o microfone

Os três controles de áudio começam desativados. Ative a reprodução ou o microfone no perfil do PC e reconecte-se. O microfone também exige permissão do macOS.

Para alterar essas opções sem se reconectar, ative **Controlar som e microfone na sessão** antes de iniciar a sessão. Os dois canais serão negociados ao entrar. O Windows pode continuar enviando dados de áudio mesmo com o som silenciado. Para evitar esse tráfego, deixe desativados o controle durante a sessão e a reprodução.

## Winvela MCP

O servidor MCP local do Winvela vem desativado. Não é preciso instalar nada no computador remoto. Mantenha o Winvela aberto no mesmo Mac que executa o Codex.

**Ajustes** (⌘,) → **Agentes de IA** → **MCP…**

Primeiro ative o MCP. Depois marque apenas os perfis salvos que deseja compartilhar. Comece com um PC de teste.

> O agente pode executar comandos com as permissões do usuário remoto. O provedor de IA pode receber capturas de tela, saídas do terminal e nomes de arquivos. Feche documentos confidenciais. Digite senhas apenas no Winvela.

### Configurar o Codex

Use as ferramentas de `winvela` no Codex e deixe o Codex iniciar o Winvela diretamente com `--mcp`. Um script em Python ou de shell pode impedir que o Winvela verifique a identidade do Codex e deixar a opção **Permitir sempre** indisponível.

Escolha um método. No Winvela, clique em **Codex** → **Copiar**. Adicione o bloco a `~/.codex/config.toml` ou atualize a seção existente sem duplicá-la. O exemplo considera o Winvela instalado em Aplicativos.

```toml
[mcp_servers.winvela]
command = "/Applications/Winvela.app/Contents/MacOS/Winvela"
args = ["--mcp"]
```

Se você tiver a CLI do Codex, poderá executar o primeiro comando no Terminal em vez de editar o arquivo. O segundo verifica os dois métodos. Ajuste o caminho se tiver movido o app.

```sh
codex mcp add winvela -- /Applications/Winvela.app/Contents/MacOS/Winvela --mcp
codex mcp get winvela
```

**Após a configuração e cada atualização do Winvela**, abra o Winvela, encerre por completo o app em que usa o Codex (⌘Q) e abra-o novamente. Se usar o Codex CLI, encerre-o e reinicie-o no Terminal. Confira se `winvela` aparece na lista de `/mcp`.

Para outros clientes MCP, copie a configuração **JSON** do Winvela. [Codex MCP ↗](https://developers.openai.com/codex/mcp/)

### Primeiro teste e permissões

> Mostre os perfis compartilhados e as sessões ativas do Winvela. Não se conecte nem solicite o controle.

Confirme apenas as solicitações que você iniciou. Clique em **Permitir** no Winvela em até 55 segundos. O nome do cliente não é verificado. Várias conversas podem compartilhar o mesmo processo e o acesso à lista.

A conexão pode interromper quem estiver usando o PC. Verifique a identidade do servidor no Winvela. Autorize o controle separadamente para uma sessão visível por vez. O Winvela não pede confirmação para cada ação durante esse período.

**Permitir sempre** mantém a decisão para o cliente verificado mesmo após reiniciar. A lista vale para a seleção atual. Conexão e controle são salvos separadamente para cada perfil. Todas as conversas do cliente compartilham a permissão. Interromper o controle manualmente apaga a permissão correspondente. Use **Redefinir permissões** nos ajustes de MCP para apagar todas as decisões.

Para o próximo teste, abra um documento em branco em uma sessão RDP de teste e mantenha a janela visível. Se houver várias sessões, indique o nome da que deseja usar.

> Solicite o controle da minha sessão RDP de teste. Descreva a janela ativa e devolva o controle imediatamente, sem digitar nem clicar.

Aguarde o fim das transferências pela área de transferência RDP. A sincronização fica pausada durante o controle. Para assistência remota, selecione a sessão aberta e obtenha a autorização de controle do usuário do Windows em separado.

Clique em **MCP** na barra de menus do macOS ou escolha **Winvela → Parar o controle por MCP**. A sessão permanecerá aberta. Os comandos já enviados não são desfeitos. A permissão expira após 5 minutos de inatividade ou 15 minutos no total. Desative o MCP para revogar também o acesso à lista.

### 14 ferramentas MCP

Comece com uma das duas ferramentas de listagem. Use `profileId` para conectar e `sessionId` para ações na sessão. As últimas oito ferramentas exigem controle.

| Ferramenta | Protocolo | Função |
| --- | --- | --- |
| `winvela_list_connections` | RDP, VNC, SSH, SFTP | Listar perfis compartilhados e protocolos |
| `winvela_list_sessions` | Todos | Listar sessões e seus estados |
| `winvela_session_stats` | Todos | Consultar dados disponíveis de transporte, latência e tela |
| `winvela_request_connection` | RDP, VNC, SSH, SFTP | Solicitar conexão com um perfil salvo |
| `winvela_request_control` | Todos | Solicitar controle temporário |
| `winvela_release_control` | Todos | Devolver o controle sem desconectar |
| `winvela_screenshot` | RDP, VNC, Assistência remota | Capturar só a área de trabalho remota, até 1600 pixels no lado maior |
| `winvela_mouse` | RDP, VNC, Assistência remota | Mover o ponteiro, clicar, arrastar ou rolar com `frameId` e as coordenadas da última captura |
| `winvela_type_text` | RDP, VNC, Assistência remota, SSH | Digitar texto na área de trabalho ou no SSH |
| `winvela_key` | RDP, VNC, Assistência remota, SSH | Enviar uma tecla ou um atalho, inclusive Enter |
| `winvela_terminal` | SSH | Ler as linhas visíveis do SSH |
| `winvela_sftp_list` | SFTP | Listar até 100 itens remotos por página |
| `winvela_sftp_open` | SFTP | Abrir uma pasta remota |
| `winvela_sftp_transfer` | SFTP | Solicitar envio ou download. Você escolhe os arquivos locais ou o destino no Mac |

### Solução de problemas

Se faltarem ferramentas ou aparecer o erro `Transport closed`, verifique o caminho do Winvela com `codex mcp get winvela` e reinicie o Codex. Se faltar um PC, confira o perfil salvo e a seleção. Para enviar comandos, restaure a janela da sessão e feche os diálogos locais. Repita solicitações expiradas.

Para remover a entrada do Codex, execute `codex mcp remove winvela`.

[Referência técnica (EN)](../mcp.md)

## Atualizar o Winvela

Enquanto está aberto, o Winvela procura versões estáveis no GitHub uma vez por dia. Desative **Verificação automática** em **Ajustes** (⌘,) para interromper as verificações em segundo plano. A qualquer momento, escolha **Winvela** → **Buscar atualizações…**

O aviso automático aparece ao voltar a **Conexões** sem sessões abertas nem alterações de perfil pendentes. Se houver notas da versão, você poderá percorrê-las na janela de atualização no idioma original.

Escolha **Mais tarde** para adiar ou **Instalar ao sair** para baixar e verificar a nova versão. Aguarde a confirmação de que a atualização está pronta. Para cancelá-la, abra o item de atualização no menu Winvela e escolha **Cancelar atualização**.

Encerre as sessões e saia do Winvela normalmente. A nova versão entrará em vigor na próxima abertura. Se houver falha, confira se o Winvela está em Aplicativos e se você tem permissão de gravação. Se você assinou a própria compilação, a atualização precisa da mesma identidade de assinatura.

## Dados locais

Perfis, nomes de contas, ajustes e impressões digitais de certificados RDP e de chaves de servidor SSH ficam em `~/Library/Application Support/Winvela/`. As posições das janelas usam o domínio de preferências `local.winvela.rdp`. O serviço integrado Winvela Access salva as senhas nas Chaves do macOS. Uma solicitação de acesso às Chaves diz respeito às credenciais locais. A verificação do certificado confirma a identidade do PC remoto.
