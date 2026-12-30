# Guida all’uso di Winvela

**Winvela 0.28.4** | macOS 14+ | Apple silicon

[Tutte le lingue](../../README.md#user-guides) | [RDP](#connettersi-a-un-pc) | [VPN](#vpn) | [VNC](#vnc) | [SSH / SFTP](#ssh-e-sftp) | [Assistenza remota](#assistenza-remota) | [MCP + Codex](#winvela-mcp)

## Connettersi a un PC

1. Premi **⌘N**. Inserisci il nome o l’indirizzo IP del computer, la porta (di solito 3389) e il nome utente di Windows. Se occorre, usa il formato `DOMAIN\user`.
2. Inserisci la password di Windows. Attiva **Salva le credenziali nel portachiavi** per conservarla sul Mac. Premi **⌘S** per salvare il profilo.
3. Scegli **Connetti**. macOS potrebbe chiederti di consentire l’accesso alla rete locale. Se appare «**Verifica il certificato**», verifica l’impronta SHA-256 con il proprietario o l’amministratore del PC tramite un canale affidabile. Annulla se non riesci a confermarla.
4. **Connetti una volta** lascia invariata l’impronta salvata. **Memorizza e connetti** memorizza quella verificata per tutti i profili con lo stesso host e la stessa porta. Se cambia, verifica la nuova impronta prima di accettarla. Per eliminarla, fai clic con il tasto destro sul PC e scegli **Dimentica certificato**.

Usa **Importa** per selezionare le connessioni da Windows App o da file `.rdp`. Puoi anche trascinare i file sul modulo. Controlla indirizzi e account prima di salvare. Winvela scarta le password e ignora i profili RemoteApp e RD Gateway. Se l’esportazione da Windows App non è disponibile, usa i file `.rdp`.

## VPN

**Impostazioni** (⌘,) → **Profili VPN** → **VPN…** → **Importa…**

Importa un file `.conf` attendibile per WireGuard o AmneziaWG oppure `.ovpn` per OpenVPN. Winvela lo salva nel Portachiavi e lo usa solo per le connessioni selezionate.

Per OpenVPN usa un profilo con certificati e chiavi incorporati. Se contiene `auth-user-pass`, inserisci le credenziali VPN durante l’importazione.

Assegna un nome al profilo, salvalo e verifica la connessione. Nella scheda del PC scegli la VPN e premi **⌘S**. Il tunnel si chiude con l’ultima sessione.

Usa l’IP interno del PC o un nome risolto dal DNS della VPN. `AllowedIPs` si applica solo a WireGuard e AmneziaWG. Se la VPN non funziona, Winvela non si collega direttamente.

## Assistenza remota

**File → Verifica invito di Windows…**

`.msrcIncident` (v2) — Inserisci la password dell’invito. Winvela verifica il file su questo Mac senza connettersi al PC né salvare la password.

**Richiedi visualizzazione** (SHA-2) — Modalità sperimentale. Scegli un indirizzo su una rete attendibile o una VPN. Lo schermo appare dopo il consenso dell’utente Windows. Fai clic su **Richiedi controllo** e attendi una seconda autorizzazione da parte dell’utente Windows. Premi **Esc** per tornare alla sola visualizzazione.

Se l’utente Windows rifiuta o revoca il controllo, puoi continuare a vedere lo schermo. Se non risponde entro 60 secondi, riconnettiti prima di riprovare. Chiudi la finestra per terminare. L’assistenza remota non condivide appunti, file, audio o microfono.

## VNC

**⌘N** → **Protocollo** → **VNC**

Scegli **VNC** e inserisci indirizzo del server, porta (di solito 5900) e password VNC. Inserisci da 1 a 8 caratteri ASCII stampabili.

Il server imposta la risoluzione. Audio, appunti condivisi e impostazioni dello schermo di Windows sono disponibili solo con RDP.

La connessione VNC diretta non cifra la sessione. Usa una rete affidabile o una VPN e una password dedicata a VNC.

Collegati prima allo stesso computer tramite SSH. Verifica e memorizza la chiave del server. In **Tunnel SSH** seleziona un profilo SSH con una password salvata o una chiave privata senza passphrase. Consenti solo connessioni locali sul server VNC. Winvela raggiunge la porta VNC di `127.0.0.1` tramite SSH. Se il tunnel non funziona, Winvela non tenta una connessione diretta.

## SSH e SFTP

Premi **⌘N** e scegli **SSH** per il terminale integrato o **SFTP** per esplorare i file. Crea un profilo per ogni protocollo. Inserisci l’indirizzo del server, la porta (di solito 22) e il nome utente. Scegli il metodo in **Autenticazione**.

- **Password** è l’opzione predefinita. Inserisci la password del server. Se attivi **Salva le credenziali nel portachiavi**, Winvela salva separatamente le password di SSH e SFTP.
- Per usare una chiave, seleziona **Chiave privata** e fai clic su **Scegli chiave…**. Apri il file della chiave privata, spesso presente nella cartella nascosta `~/.ssh`. Il file `.pub` contiene la chiave pubblica. Se la chiave privata è cifrata, inserisci la passphrase a ogni connessione. Il profilo conserva solo il percorso della chiave. Winvela non memorizza la passphrase.

Fai clic su **Connetti**. Verifica l’impronta SHA-256 della chiave del server con l’amministratore tramite un canale affidabile. Scegli **Memorizza e connetti** per considerare attendibile la chiave sia per SSH sia per SFTP allo stesso indirizzo e sulla stessa porta. Se la chiave cambia, verifica la nuova impronta prima di accettarla. In caso di dubbi, annulla la connessione.

Nel terminale **SSH**, Winvela attende che il server mostri il primo carattere di ogni riga, poi mostra subito i successivi. I programmi remoti possono nascondere la digitazione senza preavviso. Prima di inserire dati riservati, disattiva l’anteprima con il pulsante della tastiera nella barra degli strumenti. La modifica vale per la sessione corrente.

In **SFTP**, fai doppio clic su una cartella per aprirla o premi **⌘↑** per salire di un livello. Fai clic su **Carica** per selezionare file e cartelle del Mac da inviare alla cartella aperta sul server. Per scaricarli, seleziona gli elementi sul server, fai clic su **Scarica** e scegli una cartella sul Mac. Tieni premuto **⌘** per selezionare elementi singoli o **Maiuscole** (**Shift**) per un intervallo.

In entrambe le direzioni vengono trasferite tutte le sottocartelle, anche quelle vuote. Escludi i collegamenti simbolici e i file speciali. Scegli una destinazione senza elementi con lo stesso nome. Winvela non sovrascrive i dati esistenti. Puoi controllare la velocità e il tempo rimanente o annullare il trasferimento.

## Gestire più desktop

Fai clic sul pulsante mobile per mostrare la barra degli strumenti. Trascinalo per spostarlo. L’icona della barra laterale apre l’elenco delle sessioni e delle connessioni. Scegli **Nascondi** oppure fissa la barra per riservarle uno spazio sopra il desktop.

Attiva **Apri in una finestra separata** per ripristinare posizione e dimensioni della finestra di questo PC alle connessioni successive. Puoi spostare una sessione tra finestre senza riconnetterti. Quando chiudi una finestra separata, la connessione resta nell’elenco delle sessioni. Per terminarla scegli **Disconnetti**. Uscendo da Winvela chiudi tutte le connessioni.

| Scorciatoia | Azione |
| --- | --- |
| ⌘N | Nuovo computer |
| ⌘⇧N | Nuova cartella |
| ⌘O | Importa file .rdp |
| ⌘S | Salva |
| ⌘1 | Torna a **Connessioni** |
| ⌘F | Cercare nel terminale SSH o tra i PC salvati. In RDP e VNC, inviare Ctrl+F |
| ⌘, | Aprire le impostazioni di lingua, appunti, aggiornamenti e MCP |
| ⌘⇧B | Fissare o nascondere la barra in RDP e VNC. Mostrarla o nasconderla in SSH e SFTP |
| ⌘↑ | SFTP — Cartella superiore |
| ⌘↓ / ↩ | Nell’elenco SFTP, aprire la cartella selezionata o avviare il download |
| ⌘R | Aggiornare l’elenco SFTP |
| ⌃⌘F | Entra o esci dalla modalità a tutto schermo |

Usa **Win** e **Ctrl Alt Del** sulla barra per inviare i relativi comandi a Windows. Fai clic sull’icona della tastiera nella barra degli strumenti. Scegli **Layout Mac** per digitare i caratteri come sul Mac o **Layout PC** per far interpretare i tasti a Windows con il suo layout. Un segno di spunta indica la modalità attiva.

## Regolare lo schermo e la rete

**Adatta alla finestra** richiede le dimensioni disponibili in pixel tenendo conto della scala Retina. Winvela adatta l’immagine mentre ridimensioni la finestra, poi richiede la nuova risoluzione se il server supporta Display Control. Con risoluzione fissa o senza questa funzione, l’immagine mantiene le proporzioni e può presentare bordi.

**Scala di Windows** regola separatamente la dimensione di testo e controlli. Ad esempio, il 150% corrisponde a 144 DPI. Salva il profilo e riconnettiti.

**Automatico (TCP + UDP)** richiede UDP oltre a TCP. La barra indica i protocolli negoziati. Le regole del server o le condizioni della rete possono limitare la connessione a TCP. Per confrontare i risultati, scegli **Solo TCP**, riconnettiti e ripeti la stessa operazione alla stessa risoluzione. L’RTT misura il tempo di andata e ritorno sulla rete. Il ritardo tra la pressione di un tasto e l’aggiornamento dell’immagine comprende anche altri tempi di elaborazione.

## Copiare testo, immagini e file

L’opzione **Appunti condivisi** è attiva per impostazione predefinita. Premi **⌘,** per disattivarla o verificare lo stato del canale nella sessione attiva. Il PC remoto può consentire il testo e bloccare i file.

- **Dal Mac a Windows** — Copia sul Mac, scegli la destinazione remota e premi **⌘V** o **Ctrl+V**. Copia i file nel Finder e incollali in una cartella di Esplora file.
- **Da Windows al Mac** — Copia nella sessione attiva e incolla sul Mac con **⌘V**. Per file e cartelle scegli **Copia** in Esplora file o premi **Ctrl+C**. Prima di incollare nel Finder, attendi «**File pronti**». Fino ad allora gli appunti potrebbero contenere l’elemento precedente. Se il menu contestuale non avvia il trasferimento, riprova con **Ctrl+C**.

L’indicatore mostra velocità e tempo residuo stimato. Cambiare sessione, aprire le impostazioni, disattivare la condivisione o copiare altro può interrompere il download. Lascia spazio per i file temporanei e per la copia di destinazione. I file da 4 GiB in su richiedono il supporto del server. Ogni percorso relativo può contenere fino a 259 unità di codice UTF-16. Non sono supportati collegamenti simbolici, file speciali o percorsi duplicati.

## Attivare l’audio o il microfono

I tre interruttori audio sono inizialmente disattivati. Attiva la riproduzione o il microfono nel profilo del PC e riconnettiti. Per il microfono serve anche l’autorizzazione di macOS.

Per modificare queste opzioni senza riconnetterti, abilita **Controlla audio e microfono in sessione** prima di collegarti. Entrambi i canali vengono negoziati all’accesso. Windows può continuare a inviare dati audio anche se disattivi il suono. Per evitare questo traffico, lascia disattivati il controllo durante la sessione e la riproduzione.

## Winvela MCP

Il server MCP locale integrato in Winvela è disattivato per impostazione predefinita. Non devi installare nulla sul PC remoto. Lascia Winvela aperta sullo stesso Mac di Codex.

**Impostazioni** (⌘,) → **Agenti IA** → **MCP…**

Attiva prima MCP, poi seleziona solo i profili salvati che intendi condividere. Inizia con un PC di prova.

> L’agente può eseguire comandi con i permessi dell’utente remoto. Il fornitore di IA può ricevere schermate, output del terminale e nomi di file. Chiudi i documenti riservati. Inserisci le password solo in Winvela.

### Configurare Codex

Usa gli strumenti di `winvela` in Codex e lascia che Codex avvii Winvela direttamente con `--mcp`. Uno script Python o di shell può impedire a Winvela di verificare l’identità di Codex e rendere non disponibile **Consenti sempre**.

Scegli un metodo. In Winvela fai clic su **Codex** → **Copia**. Aggiungi il blocco a `~/.codex/config.toml` o aggiorna la sezione esistente senza duplicarla. L’esempio presuppone che Winvela sia in Applicazioni.

```toml
[mcp_servers.winvela]
command = "/Applications/Winvela.app/Contents/MacOS/Winvela"
args = ["--mcp"]
```

Se hai installato la CLI di Codex, in alternativa esegui il primo comando in Terminale. Il secondo verifica entrambe le configurazioni. Adatta il percorso se hai spostato l’app.

```sh
codex mcp add winvela -- /Applications/Winvela.app/Contents/MacOS/Winvela --mcp
codex mcp get winvela
```

**Dopo la configurazione e ogni aggiornamento di Winvela**, apri Winvela, esci completamente dall’app in cui usi Codex (⌘Q) e riaprila. Se usi Codex CLI, esci e riavvialo in Terminale. Verifica che `winvela` compaia nell’elenco di `/mcp`.

Per altri client MCP, copia la configurazione **JSON** da Winvela. [Codex MCP ↗](https://developers.openai.com/codex/mcp/)

### Prima prova e autorizzazioni

> Elenca i profili condivisi e le sessioni attive di Winvela. Non connetterti e non chiedere il controllo.

Conferma solo le richieste che hai avviato. Fai clic su **Consenti** in Winvela entro 55 secondi. Il nome del client non viene verificato. Più chat possono condividere lo stesso processo e l’accesso all’elenco.

La connessione può interrompere il lavoro al PC. Verifica l’identità del server in Winvela. Il controllo richiede un’autorizzazione separata per una sola sessione visibile. Dopo l’approvazione Winvela non chiede conferma per ogni azione.

**Consenti sempre** ricorda questa azione per il client verificato anche dopo il riavvio. L’elenco riguarda la selezione attuale. Connessione e controllo si salvano separatamente per ogni profilo. Il permesso vale per tutte le chat del client. Interrompendo manualmente il controllo si cancella il relativo permesso. Usa **Reimposta autorizzazioni** nelle impostazioni MCP per cancellare tutte le decisioni.

Per la seconda prova apri un documento vuoto in una sessione RDP di test e lascia la finestra visibile. Se hai più sessioni aperte, specifica il nome di quella da usare.

> Chiedi il controllo della mia sessione RDP di prova. Descrivi la finestra attiva e restituisci subito il controllo senza digitare né fare clic.

Attendi la fine dei trasferimenti tramite gli appunti RDP. La sincronizzazione si sospende durante il controllo. Per l’assistenza remota, seleziona la sessione aperta e ottieni separatamente il consenso dell’utente Windows al controllo.

Fai clic su **MCP** nella barra dei menu di macOS o scegli **Winvela → Interrompi controllo MCP**. La sessione rimane aperta. Non annulla i comandi già inviati. Il permesso scade dopo 5 minuti di inattività o 15 minuti totali. Disattiva MCP per revocare anche l’accesso all’elenco.

### 14 strumenti MCP

Usa prima uno dei due strumenti di elenco. Per connetterti usa `profileId`, per le azioni nella sessione usa `sessionId`. Gli ultimi otto strumenti richiedono il controllo.

| Strumento | Protocollo | Funzione |
| --- | --- | --- |
| `winvela_list_connections` | RDP, VNC, SSH, SFTP | Mostrare profili condivisi e protocolli |
| `winvela_list_sessions` | Tutti | Elencare le sessioni e il loro stato |
| `winvela_session_stats` | Tutti | Leggere i dati disponibili su trasporto, latenza e schermo |
| `winvela_request_connection` | RDP, VNC, SSH, SFTP | Chiedere la connessione a un profilo salvato |
| `winvela_request_control` | Tutti | Chiedere il controllo temporaneo |
| `winvela_release_control` | Tutti | Restituire il controllo senza disconnettersi |
| `winvela_screenshot` | RDP, VNC, Assistenza remota | Acquisire solo il desktop remoto, fino a 1600 pixel sul lato lungo |
| `winvela_mouse` | RDP, VNC, Assistenza remota | Muovere il puntatore, fare clic, trascinare o scorrere con `frameId` e le coordinate dell’ultima schermata |
| `winvela_type_text` | RDP, VNC, Assistenza remota, SSH | Digitare testo sul desktop o in SSH |
| `winvela_key` | RDP, VNC, Assistenza remota, SSH | Inviare un tasto o una combinazione, incluso Invio |
| `winvela_terminal` | SSH | Leggere le righe visibili di SSH |
| `winvela_sftp_list` | SFTP | Elencare fino a 100 elementi remoti per pagina |
| `winvela_sftp_open` | SFTP | Aprire una cartella remota |
| `winvela_sftp_transfer` | SFTP | Richiedere un caricamento o un download. Scegli tu i file locali o la destinazione sul Mac |

### Risoluzione dei problemi

Se mancano strumenti o compare `Transport closed`, verifica il percorso di Winvela con `codex mcp get winvela` e riavvia Codex. Se manca un PC, verifica il profilo salvato e la selezione. Per inviare input, ripristina la finestra e chiudi i dialoghi locali. Ripeti le richieste scadute.

Per rimuovere la voce da Codex, esegui `codex mcp remove winvela`.

[Riferimento tecnico (EN)](../mcp.md)

## Aggiornare Winvela

Mentre è aperta, Winvela cerca ogni giorno nuove versioni stabili su GitHub. Per interrompere la ricerca in background, disattiva **Verifica automatica** in **Impostazioni** (⌘,). Per la ricerca manuale scegli **Winvela** → **Cerca aggiornamenti…**

L’avviso automatico appare quando torni in **Connessioni** senza sessioni aperte o modifiche ai profili da salvare. Se l’autore ha incluso note di rilascio, puoi scorrerle nella finestra di aggiornamento nella lingua originale.

Scegli **Più tardi** per rimandare o **Installa all’uscita** per scaricare e verificare la nuova versione. Attendi il messaggio di conferma. Per annullare un aggiornamento già pronto, apri la voce relativa all’aggiornamento nel menu Winvela e scegli **Annulla aggiornamento**.

Termina le sessioni ed esci normalmente da Winvela. La nuova versione sarà attiva al prossimo avvio. In caso di errore, verifica che Winvela sia in Applicazioni e di avere i permessi di scrittura. Una build firmata con il tuo certificato richiede un aggiornamento firmato con la stessa identità.

## Dati locali

Profili, nomi degli account, preferenze e impronte dei certificati RDP e delle chiavi dei server SSH si trovano in `~/Library/Application Support/Winvela/`. Il dominio delle preferenze `local.winvela.rdp` conserva la posizione delle finestre. Il servizio integrato Winvela Access salva le password nel portachiavi di macOS. Una richiesta del portachiavi riguarda le credenziali locali. Il certificato identifica il PC remoto.
