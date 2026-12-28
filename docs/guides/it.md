# Guida all’uso di Winvela

[Tutte le lingue](../../README.md#user-guides)

## Connettersi a un PC

1. Premi **⌘N**. Inserisci il nome o l’indirizzo IP del computer, la porta (di solito 3389) e il nome utente di Windows. Se occorre, usa il formato `DOMAIN\user`.
2. Inserisci la password di Windows. Attiva **Salva le credenziali nel portachiavi** per conservarla sul Mac. Premi **⌘S** per salvare il profilo.
3. Scegli **Connetti**. macOS potrebbe chiederti di consentire l’accesso alla rete locale. Se appare «**Verifica il certificato**», verifica l’impronta SHA-256 con il proprietario o l’amministratore del PC tramite un canale affidabile. Annulla se non riesci a confermarla.
4. **Connetti una volta** lascia invariata l’impronta salvata. **Memorizza e connetti** memorizza quella verificata per tutti i profili con lo stesso host e la stessa porta. Se cambia, verifica la nuova impronta prima di accettarla. Per eliminarla, fai clic con il tasto destro sul PC e scegli **Dimentica certificato**.

Usa **Importa** per selezionare le connessioni da Windows App o da file `.rdp`. Puoi anche trascinare i file sul modulo. Controlla indirizzi e account prima di salvare. Winvela scarta le password e ignora i profili RemoteApp e RD Gateway. Se l’esportazione da Windows App non è disponibile, usa i file `.rdp`.

## Assistenza remota

**File → Verifica invito di Windows…**

`.msrcIncident` (v2) — Inserisci la password dell’invito. Winvela verifica il file su questo Mac senza connettersi al PC né salvare la password.

**Richiedi visualizzazione** (SHA-2) — Modalità sperimentale. Scegli un indirizzo su una rete attendibile o una VPN. Lo schermo appare dopo il consenso dell’utente Windows. Fai clic su **Richiedi controllo** e attendi una seconda autorizzazione da parte dell’utente Windows. Premi **Esc** per tornare alla sola visualizzazione.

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

## Winvela MCP

**⌘,** → **Agenti IA** → **MCP…**

Scegli le connessioni visibili agli agenti locali. Autorizza separatamente elenco, singole connessioni e controllo. Lascia Winvela aperta.

Attiva MCP e copia la configurazione nel client. L’agente può eseguire comandi e inviare il contenuto dello schermo al proprio fornitore. Premi **Interrompi** per riprendere il controllo senza disconnetterti. Il permesso scade dopo 5 minuti di inattività o 15 minuti in totale.

[Winvela MCP (EN)](../mcp.md)

## Gestire più desktop

Fai clic sul pulsante mobile per mostrare la barra degli strumenti. Trascinalo per spostarlo. L’icona della barra laterale apre l’elenco delle sessioni e delle connessioni. Scegli **Nascondi** oppure fissa la barra per riservarle uno spazio sopra il desktop.

Attiva **Apri in una finestra separata** per ripristinare posizione e dimensioni della finestra di questo PC alle connessioni successive. Puoi spostare una sessione tra finestre senza riconnetterti. Quando chiudi una finestra separata, la connessione resta nell’elenco delle sessioni. Per terminarla scegli **Disconnetti**. Uscendo da Winvela chiudi tutte le connessioni.

| Scorciatoia | Azione |
| --- | --- |
| ⌘1 | Torna a **Connessioni** |
| ⌘F | Invia Ctrl+F alla sessione Windows attiva o cerca un PC salvato in **Connessioni** |
| ⌘, | Cambia la lingua o la condivisione degli appunti per tutte le finestre |
| ⌘⇧B | Fissa o sgancia la barra della sessione |
| ⌃⌘F | Entra o esci dalla modalità a tutto schermo |

Usa **Win** e **Ctrl Alt Del** sulla barra per inviare i relativi comandi a Windows. **Testo** invia caratteri secondo la disposizione della tastiera del Mac. Scegli **Tasti** per le app che richiedono la pressione dei tasti fisici e usano la disposizione di Windows.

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

## Aggiornare Winvela

Mentre è aperta, Winvela cerca ogni giorno nuove versioni stabili su GitHub. Per interrompere la ricerca in background, disattiva **Verifica automatica** in **Impostazioni** (⌘,). Per la ricerca manuale scegli **Winvela** → **Cerca aggiornamenti…**

L’avviso automatico appare quando torni in **Connessioni** senza sessioni aperte o modifiche ai profili da salvare. Se l’autore ha incluso note di rilascio, puoi scorrerle nella finestra di aggiornamento nella lingua originale.

Scegli **Più tardi** per rimandare o **Installa all’uscita** per scaricare e verificare la nuova versione. Attendi il messaggio di conferma. Per annullare un aggiornamento già pronto, apri la voce relativa all’aggiornamento nel menu Winvela e scegli **Annulla aggiornamento**.

Termina le sessioni ed esci normalmente da Winvela. La nuova versione sarà attiva al prossimo avvio. In caso di errore, verifica che Winvela sia in Applicazioni e di avere i permessi di scrittura. Una build firmata con il tuo certificato richiede un aggiornamento firmato con la stessa identità.

## Dati locali

Profili, nomi degli account, preferenze e impronte dei certificati RDP e delle chiavi dei server SSH si trovano in `~/Library/Application Support/Winvela/`. Il dominio delle preferenze `local.winvela.rdp` conserva la posizione delle finestre. Il servizio integrato Winvela Access salva le password nel portachiavi di macOS. Una richiesta del portachiavi riguarda le credenziali locali. Il certificato identifica il PC remoto.
