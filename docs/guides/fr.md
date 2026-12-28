# Guide d’utilisation de Winvela

[Toutes les langues](../../README.md#user-guides)

## Se connecter à un PC

1. Appuyez sur **⌘N**. Saisissez le nom ou l’adresse IP du PC, le port (généralement 3389) et le nom d’utilisateur Windows. Au besoin, utilisez le format `DOMAIN\user`.
2. Entrez le mot de passe Windows. Pour le conserver sur ce Mac, activez « **Enregistrer les identifiants dans le trousseau** ». Enregistrez le profil avec **⌘S**.
3. Cliquez sur « **Se connecter** ». macOS peut demander l’accès au réseau local. Si « **Vérifiez le certificat** » apparaît, confirmez l’empreinte SHA-256 auprès du propriétaire ou de l’administrateur du PC par un canal de confiance. En cas de doute, annulez la connexion.
4. « **Se connecter une fois** » laisse l’empreinte enregistrée intacte. « **Mémoriser et se connecter** » enregistre l’empreinte vérifiée pour tous les profils utilisant le même hôte et le même port. Si elle change, vérifiez la nouvelle avant de l’accepter. Pour supprimer une empreinte, faites un clic droit sur le PC et choisissez « **Oublier le certificat** ».

Utilisez « **Importer** » pour sélectionner des connexions de Windows App ou des fichiers `.rdp`. Vous pouvez aussi faire glisser les fichiers sur le formulaire. Vérifiez les adresses et les comptes avant d’enregistrer. Winvela ignore les mots de passe et les profils RemoteApp et RD Gateway. Si l’exportation depuis Windows App est indisponible, utilisez des fichiers `.rdp`.

## Assistance à distance

**Fichier → Vérifier une invitation Windows…**

`.msrcIncident` (v2) — Saisissez le mot de passe de l’invitation. Winvela vérifie le fichier sur ce Mac sans se connecter au PC ni enregistrer le mot de passe.

**Demander à voir l’écran** (SHA-2) — Mode expérimental. Choisissez une adresse sur un réseau de confiance ou un VPN. L’écran apparaît après accord de l’utilisateur Windows. Cliquez sur **Demander le contrôle** et attendez une seconde autorisation sous Windows. Appuyez sur **Échap** pour revenir au mode de visualisation.

## VNC

**⌘N** → **Protocole** → **VNC**

Choisissez **VNC** et saisissez l’adresse du serveur, le port (généralement 5900) et le mot de passe VNC. Saisissez de 1 à 8 caractères ASCII imprimables.

Le serveur définit la résolution. L’audio, le presse-papiers partagé et les réglages d’affichage Windows nécessitent RDP.

Une connexion VNC directe ne chiffre pas la session. Utilisez un réseau de confiance ou un VPN et un mot de passe réservé à VNC.

Connectez-vous d’abord en SSH au même ordinateur. Vérifiez et mémorisez la clé du serveur. Sous **Tunnel SSH**, choisissez un profil SSH avec un mot de passe enregistré ou une clé privée sans phrase secrète. Configurez le serveur VNC pour accepter uniquement les connexions locales. Winvela accède au port VNC sur `127.0.0.1` via SSH. En cas d’échec du tunnel, Winvela ne tente pas de connexion directe.

## SSH et SFTP

Appuyez sur **⌘N** et choisissez **SSH** pour utiliser le terminal intégré ou **SFTP** pour parcourir les fichiers. Créez un profil distinct pour chaque protocole. Saisissez l’adresse du serveur, le port (généralement 22) et le nom d’utilisateur. Choisissez une méthode sous « **Authentification** ».

- « **Mot de passe** » est le choix par défaut. Saisissez le mot de passe du serveur. Si vous activez « **Enregistrer les identifiants dans le trousseau** », Winvela enregistre séparément les mots de passe SSH et SFTP.
- Sélectionnez « **Clé privée** », puis cliquez sur « **Choisir une clé…** ». Ouvrez le fichier de clé privée, souvent situé dans le dossier masqué `~/.ssh`. Le fichier `.pub` contient la clé publique. Si la clé privée est chiffrée, saisissez sa phrase secrète à chaque connexion. Le profil ne conserve que le chemin de la clé. Winvela ne mémorise pas la phrase secrète.

Cliquez sur « **Se connecter** ». Confirmez l’empreinte SHA-256 de la clé du serveur auprès de l’administrateur par un canal de confiance. Choisissez « **Mémoriser et se connecter** » pour approuver cette clé pour SSH et SFTP à la même adresse et sur le même port. Si la clé change, vérifiez la nouvelle empreinte avant de l’accepter. En cas de doute, annulez la connexion.

Dans le terminal **SSH**, Winvela attend que le serveur affiche le premier caractère de chaque ligne, puis affiche les suivants immédiatement. Un programme distant peut masquer la saisie sans avertissement. Avant de saisir des données sensibles, désactivez l’aperçu avec le bouton du clavier dans la barre d’outils. Ce réglage vaut pour la session en cours.

Dans **SFTP**, double-cliquez sur un dossier pour l’ouvrir. Appuyez sur **⌘↑** pour remonter d’un niveau. Cliquez sur « **Envoyer** » pour sélectionner des fichiers et dossiers du Mac à transférer dans le dossier ouvert sur le serveur. Pour les télécharger, sélectionnez les éléments sur le serveur, cliquez sur « **Télécharger** » et choisissez un dossier sur le Mac. Maintenez **⌘** pour sélectionner des éléments séparés ou **Maj** (**Shift**) pour une plage.

Les transferts dans les deux sens incluent tous les sous-dossiers, même vides. Excluez les liens symboliques et les fichiers spéciaux. Choisissez une destination sans éléments de même nom. Winvela ne remplace pas les données existantes. Vous pouvez suivre la vitesse et le temps restant ou annuler le transfert.

## Winvela MCP

**⌘,** → **Agents IA** → **MCP…**

Choisissez les connexions visibles par les agents locaux. Autorisez séparément la liste, chaque connexion et le contrôle. Gardez Winvela ouvert.

Activez MCP et copiez la configuration dans votre client. L’agent peut exécuter des commandes et transmettre le contenu de l’écran à son fournisseur. Cliquez sur **Arrêter** pour reprendre la main sans vous déconnecter. Le contrôle expire après 5 minutes d’inactivité ou 15 minutes au total.

[Winvela MCP (EN)](../mcp.md)

## Gérer plusieurs bureaux

Cliquez sur le bouton flottant pour afficher la barre d’outils. Faites-le glisser pour le déplacer. L’icône de la barre latérale donne accès aux sessions et aux connexions. Cliquez sur « **Masquer** » ou épinglez la barre pour lui réserver une place au-dessus du bureau.

Activez « **Ouvrir dans une fenêtre séparée** » pour retrouver la taille et la position de la fenêtre de ce PC à la prochaine connexion. Vous pouvez déplacer une session entre les fenêtres sans vous reconnecter. Si vous fermez une fenêtre séparée, la connexion reste dans la liste des sessions. Cliquez sur « **Déconnecter** » pour y mettre fin. Quitter Winvela ferme toutes les connexions.

| Raccourci | Action |
| --- | --- |
| ⌘1 | Revenir à « **Connexions** » |
| ⌘F | Envoyer Ctrl+F à la session Windows active ou rechercher un PC dans « **Connexions** » |
| ⌘, | Modifier la langue ou le partage du presse-papiers pour toutes les fenêtres |
| ⌘⇧B | Épingler ou détacher la barre d’outils de la session |
| ⌃⌘F | Activer ou quitter le plein écran |

Les boutons **Win** et **Ctrl Alt Del** envoient ces raccourcis à Windows. Le mode « **Texte** » envoie les caractères selon la disposition du clavier du Mac. Choisissez « **Touches** » pour les logiciels qui attendent des frappes physiques et utilisent la disposition Windows.

## Régler l’affichage et le transport réseau

« **Adapter à la fenêtre** » demande les dimensions disponibles en pixels en tenant compte de l’échelle Retina. Winvela adapte l’image pendant le redimensionnement de la fenêtre, puis demande la nouvelle résolution si le serveur prend en charge Display Control. Avec une résolution fixe ou sans cette fonction, l’image conserve ses proportions et des marges peuvent apparaître.

« **Échelle Windows** » règle séparément la taille du texte et des commandes. Par exemple, 150 % correspond à 144 DPI. Enregistrez le profil et reconnectez-vous.

« **Auto (TCP + UDP)** » demande UDP en plus de TCP. La barre indique les protocoles négociés. Le réseau ou les règles du serveur peuvent limiter la connexion à TCP. Pour comparer, choisissez « **TCP uniquement** », reconnectez-vous et répétez la même tâche à résolution identique. Le RTT mesure le temps d’aller-retour sur le réseau. D’autres délais interviennent entre la frappe et l’affichage de l’image suivante.

## Copier du texte, des images et des fichiers

L’option « **Presse-papiers partagé** » est activée par défaut. Appuyez sur **⌘,** pour la désactiver ou vérifier l’état du canal de la session active. Le PC distant peut autoriser le texte et bloquer les fichiers.

- **Du Mac vers Windows** — Copiez sur le Mac, sélectionnez la destination distante et appuyez sur **⌘V** ou **Ctrl+V**. Copiez les fichiers dans le Finder et collez-les dans un dossier de l’Explorateur de fichiers.
- **De Windows vers le Mac** — Copiez dans la session active et collez sur le Mac avec **⌘V**. Pour les fichiers et dossiers, choisissez **Copier** dans l’Explorateur ou appuyez sur **Ctrl+C**. Attendez le message « **Fichiers prêts** » avant de coller dans le Finder. Le presse-papiers peut encore contenir l’élément précédent. Si le menu contextuel ne lance pas le transfert, essayez **Ctrl+C**.

L’indicateur affiche le débit et le temps restant estimé. Changer de session, ouvrir les réglages, désactiver le partage ou copier un autre élément peut annuler le téléchargement. Prévoyez de la place pour les fichiers temporaires et la copie de destination. Le serveur doit prendre en charge les fichiers de 4 Gio ou plus pour les transférer. Chaque chemin relatif est limité à 259 unités de code UTF-16. Les liens symboliques, fichiers spéciaux et chemins en double sont exclus.

## Activer le son ou le micro

Les trois options audio sont désactivées au départ. Activez la lecture ou le micro dans le profil du PC et reconnectez-vous. Le micro nécessite aussi l’autorisation de macOS.

Pour modifier ces réglages sans vous reconnecter, activez « **Contrôler le son et le micro en session** » avant la connexion. Les deux canaux sont alors négociés à l’ouverture de la session. Windows peut continuer à transmettre des données audio même si vous coupez le son. Pour éviter ce trafic, laissez désactivés la lecture et le contrôle en cours de session.

## Mettre Winvela à jour

Lorsque Winvela est ouverte, elle recherche chaque jour une version stable sur GitHub. Pour arrêter les vérifications en arrière-plan, désactivez « **Vérification automatique** » dans « **Réglages** » (⌘,). Pour une vérification manuelle, choisissez **Winvela** → **Rechercher des mises à jour…**

La notification automatique apparaît à votre retour dans « **Connexions** » si aucune session n’est ouverte et si aucun profil n’a de modifications en attente. Vous pouvez faire défiler les notes de version dans la fenêtre de mise à jour, dans leur langue d’origine, si l’auteur en a fourni.

Choisissez « **Plus tard** » pour reporter la mise à jour ou « **Installer à la fermeture** » pour télécharger et vérifier la nouvelle version. Attendez le message de confirmation. Pour annuler une mise à jour prête à installer, ouvrez l’entrée correspondante du menu Winvela et choisissez « **Annuler la mise à jour** ».

Terminez vos sessions et quittez Winvela normalement. La nouvelle version s’ouvrira au prochain lancement. En cas d’échec, vérifiez que Winvela se trouve dans Applications et que vous disposez des droits d’écriture. Si vous avez signé votre propre version, la mise à jour doit porter la même identité de signature.

## Données locales

Les profils, noms de compte, réglages et empreintes des certificats RDP et des clés de serveur SSH sont stockés dans `~/Library/Application Support/Winvela/`. Les positions des fenêtres utilisent le domaine de préférences `local.winvela.rdp`. Le service intégré Winvela Access enregistre les mots de passe dans le trousseau macOS. Une demande d’accès au trousseau concerne les identifiants locaux. La vérification du certificat porte sur l’identité du PC distant.
