# Guia do usuário do Winvela

[Todos os idiomas](../../README.md#user-guides)

## Conectar a um PC

1. Pressione **⌘N**. Digite o nome ou o endereço IP do computador, a porta (geralmente 3389) e o nome de usuário do Windows. Se necessário, use `DOMAIN\user`.
2. Digite a senha do Windows. Se quiser que o Winvela a memorize neste Mac, ative **Salvar credenciais nas Chaves**. Salve o perfil com **⌘S**.
3. Clique em **Conectar**. O macOS pode pedir acesso à rede local. Se aparecer a janela **Verifique o certificado**, confirme a impressão digital SHA-256 com o proprietário ou administrador do PC por um canal confiável. Cancele se não conseguir confirmá-la.
4. **Conectar uma vez** mantém a impressão digital salva. **Lembrar e conectar** salva a impressão verificada para todos os perfis com o mesmo endereço e porta. Se ela mudar, verifique a nova antes de aceitá-la. Para remover o registro, clique com o botão direito no PC e escolha **Esquecer certificado**.

Use **Importar** para selecionar conexões do Windows App ou arquivos `.rdp`. Você também pode arrastar os arquivos para o formulário. Confira os endereços e as contas antes de salvar. O Winvela descarta as senhas e ignora perfis do RemoteApp e do RD Gateway. Se a exportação do Windows App estiver indisponível, use arquivos `.rdp`.

## Assistência remota

**Arquivo → Verificar convite do Windows…**

`.msrcIncident` (v2) — Digite a senha do convite. O Winvela verifica o arquivo neste Mac sem se conectar ao PC nem salvar a senha.

**Solicitar visualização** (SHA-2) — Recurso experimental. Escolha um endereço em uma rede confiável ou VPN. A tela aparecerá após a aprovação do usuário do Windows. Clique em **Solicitar controle** e aguarde uma autorização separada do usuário do Windows. Pressione **Esc** para voltar ao modo de visualização.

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

## Winvela MCP

**⌘,** → **Agentes de IA** → **MCP…**

Escolha as conexões visíveis aos agentes locais. Autorize a lista, cada conexão e o controle separadamente. Mantenha o Winvela aberto.

Ative o MCP e copie a configuração para o cliente. O agente pode executar comandos e enviar o conteúdo da tela ao provedor do serviço. Clique em **Parar** para retomar o controle sem se desconectar. A permissão expira após 5 minutos de inatividade ou 15 minutos no total.

[Winvela MCP (EN)](../mcp.md)

## Trabalhar com várias áreas de trabalho

Clique no botão flutuante para exibir a barra de ferramentas. Arraste o botão para reposicioná-lo. O ícone da barra lateral mostra as sessões e conexões. Clique em **Ocultar** ou fixe a barra para reservar espaço acima da área de trabalho.

Ative **Abrir em janela separada** para restaurar o tamanho e a posição da janela deste PC nas próximas conexões. Você pode mover uma sessão entre janelas sem se reconectar. Ao fechar uma janela separada, a conexão permanece na lista de sessões. Clique em **Desconectar** para encerrá-la. Sair do Winvela encerra todas as conexões.

| Atalho | Ação |
| --- | --- |
| ⌘1 | Voltar a **Conexões** |
| ⌘F | Enviar Ctrl+F à sessão ativa do Windows ou buscar PCs salvos em **Conexões** |
| ⌘, | Alterar o idioma ou a área de transferência compartilhada para todas as janelas |
| ⌘⇧B | Fixar ou desafixar a barra da sessão |
| ⌃⌘F | Entrar ou sair da tela cheia |

Use **Win** e **Ctrl Alt Del** na barra para enviar esses comandos ao Windows. **Texto** envia caracteres com o layout do teclado do Mac. Escolha **Teclas** para apps que usam as teclas físicas e o layout do Windows.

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

## Atualizar o Winvela

Enquanto está aberto, o Winvela procura versões estáveis no GitHub uma vez por dia. Desative **Verificação automática** em **Ajustes** (⌘,) para interromper as verificações em segundo plano. A qualquer momento, escolha **Winvela** → **Buscar atualizações…**

O aviso automático aparece ao voltar a **Conexões** sem sessões abertas nem alterações de perfil pendentes. Se houver notas da versão, você poderá percorrê-las na janela de atualização no idioma original.

Escolha **Mais tarde** para adiar ou **Instalar ao sair** para baixar e verificar a nova versão. Aguarde a confirmação de que a atualização está pronta. Para cancelá-la, abra o item de atualização no menu Winvela e escolha **Cancelar atualização**.

Encerre as sessões e saia do Winvela normalmente. A nova versão entrará em vigor na próxima abertura. Se houver falha, confira se o Winvela está em Aplicativos e se você tem permissão de gravação. Se você assinou a própria compilação, a atualização precisa da mesma identidade de assinatura.

## Dados locais

Perfis, nomes de contas, ajustes e impressões digitais de certificados RDP e de chaves de servidor SSH ficam em `~/Library/Application Support/Winvela/`. As posições das janelas usam o domínio de preferências `local.winvela.rdp`. O serviço integrado Winvela Access salva as senhas nas Chaves do macOS. Uma solicitação de acesso às Chaves diz respeito às credenciais locais. A verificação do certificado confirma a identidade do PC remoto.
