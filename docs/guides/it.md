# Guida all’uso di Winvela

[Tutte le lingue](../../README.md#user-guides)

## Connettersi a un PC

1. Premi **⌘N**. Inserisci il nome o l’indirizzo IP del computer, la porta (di solito 3389) e il nome utente di Windows. Se occorre, usa il formato `DOMAIN\user`.
2. Inserisci la password di Windows. Attiva **Salva le credenziali nel portachiavi** per conservarla sul Mac. Premi **⌘S** per salvare il profilo.
3. Scegli **Connetti**. macOS potrebbe chiederti di consentire l’accesso alla rete locale. Se appare «**Verifica il certificato**», verifica l’impronta SHA-256 con il proprietario o l’amministratore del PC tramite un canale affidabile. Annulla se non riesci a confermarla.
4. **Connetti una volta** lascia invariata l’impronta salvata. **Memorizza e connetti** memorizza quella verificata per tutti i profili con lo stesso host e la stessa porta. Se cambia, verifica la nuova impronta prima di accettarla. Per eliminarla, fai clic con il tasto destro sul PC e scegli **Dimentica certificato**.

Usa **Importa** per selezionare le connessioni da Windows App o da file `.rdp`. Puoi anche trascinare i file sul modulo. Controlla indirizzi e account prima di salvare. Winvela scarta le password e ignora i profili RemoteApp e RD Gateway. Se l’esportazione da Windows App non è disponibile, usa i file `.rdp`.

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

Profili, nomi degli account, preferenze e impronte dei certificati si trovano in `~/Library/Application Support/Winvela/`. Il dominio delle preferenze `local.winvela.rdp` conserva la posizione delle finestre. Il servizio integrato Winvela Access salva le password nel portachiavi di macOS. Una richiesta del portachiavi riguarda le credenziali locali. Il certificato identifica il PC remoto.
