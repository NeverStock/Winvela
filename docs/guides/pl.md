# Podręcznik użytkownika Winvela

**Winvela 0.28.4** | macOS 14+ | Apple silicon

[Wszystkie języki](../../README.md#user-guides) | [RDP](#łączenie-z-komputerem) | [VPN](#vpn) | [VNC](#vnc) | [SSH / SFTP](#ssh-i-sftp) | [Pomoc zdalna](#pomoc-zdalna) | [MCP + Codex](#winvela-mcp)

## Łączenie z komputerem

1. Naciśnij **⌘N**. Podaj nazwę komputera lub adres IP, port (zwykle 3389) oraz nazwę użytkownika systemu Windows. Jeśli trzeba, użyj formatu `DOMAIN\user`.
2. Wpisz hasło do systemu Windows. Aby zapamiętać je na tym Macu, włącz opcję „**Zachowuj dane logowania w pęku kluczy**”. Zapisz profil skrótem **⌘S**.
3. Kliknij „**Połącz**”. macOS może poprosić o dostęp do sieci lokalnej. Jeśli pojawi się okno „**Sprawdź certyfikat**”, potwierdź odcisk SHA-256 u właściciela lub administratora komputera za pośrednictwem zaufanego kanału. Jeśli to niemożliwe, anuluj połączenie.
4. Opcja „**Połącz raz**” pozostawia zapisany odcisk bez zmian. „**Zapamiętaj i połącz**” zapisuje zweryfikowany odcisk dla wszystkich profili z tym samym adresem i portem. Jeśli odcisk się zmieni, sprawdź nowy przed zaakceptowaniem. Aby usunąć zapisany odcisk, kliknij komputer prawym przyciskiem i wybierz „**Zapomnij certyfikat**”.

Wybierz „**Importuj**”, aby dodać połączenia z Windows App lub plików `.rdp`. Pliki możesz też przeciągnąć na formularz. Przed zapisaniem sprawdź adresy i konta. Winvela pomija hasła oraz profile RemoteApp i RD Gateway. Jeśli eksport z Windows App jest niedostępny, użyj plików `.rdp`.

## VPN

**Ustawienia** (⌘,) → **Profile VPN** → **VPN…** → **Importuj…**

Zaimportuj zaufany plik `.conf` dla WireGuard lub AmneziaWG albo `.ovpn` dla OpenVPN. Winvela przechowa go w pęku kluczy i użyje tylko dla wybranych połączeń.

OpenVPN wymaga profilu z osadzonymi certyfikatami i kluczami. Jeśli profil zawiera `auth-user-pass`, przy imporcie podaj dane logowania do VPN.

Nazwij profil, zapisz go i sprawdź połączenie. W ustawieniach komputera wybierz VPN i naciśnij **⌘S**. Tunel zamknie się wraz z ostatnią sesją.

Użyj wewnętrznego adresu IP komputera lub nazwy rozpoznawanej przez DNS sieci VPN. `AllowedIPs` dotyczy tylko WireGuard i AmneziaWG. Jeśli VPN zawiedzie, Winvela nie połączy się bezpośrednio.

## Pomoc zdalna

**Plik → Sprawdź zaproszenie z systemu Windows…**

`.msrcIncident` (v2) — Wpisz hasło zaproszenia. Winvela sprawdzi plik na tym Macu bez łączenia się z komputerem i zapisywania hasła.

**Poproś o podgląd** (SHA-2) — Tryb eksperymentalny. Wybierz jeden adres w zaufanej sieci lub VPN. Ekran pojawi się po uzyskaniu zgody użytkownika Windows. Kliknij **Poproś o sterowanie** i poczekaj na osobną zgodę użytkownika systemu Windows. Naciśnij **Esc**, aby wrócić do podglądu.

Po odmowie lub cofnięciu zgody na sterowanie możesz nadal oglądać ekran. Jeśli w ciągu 60 sekund nie będzie odpowiedzi, połącz się ponownie przed kolejną próbą. Zamknij okno, aby zakończyć sesję. Pomoc zdalna nie udostępnia schowka, plików, dźwięku ani mikrofonu.

## VNC

**⌘N** → **Protokół** → **VNC**

Wybierz **VNC**, podaj adres serwera, port (zwykle 5900) i hasło VNC. Wpisz od 1 do 8 drukowalnych znaków ASCII.

Serwer ustala rozdzielczość. Dźwięk, wspólny schowek i ustawienia ekranu Windows są dostępne tylko przez RDP.

Bezpośrednie połączenie VNC nie szyfruje sesji. Użyj zaufanej sieci lub VPN i osobnego hasła VNC.

Najpierw połącz się przez SSH z tym samym komputerem. Sprawdź i zapamiętaj klucz serwera. W polu **Tunel SSH** wybierz profil SSH z zapisanym hasłem lub kluczem prywatnym bez hasła. Na serwerze VNC zezwól tylko na połączenia lokalne. Winvela łączy się przez SSH z portem VNC pod adresem `127.0.0.1`. W razie błędu tunelu nie próbuje połączenia bezpośredniego.

## SSH i SFTP

Naciśnij **⌘N** i wybierz **SSH**, aby użyć wbudowanego terminala, lub **SFTP**, aby przeglądać pliki. Utwórz osobny profil dla każdego protokołu. Podaj adres serwera, port (zwykle 22) i nazwę użytkownika. Wybierz metodę w polu „**Uwierzytelnianie**”.

- Domyślnie wybrana jest opcja „**Hasło**”. Wpisz hasło do serwera. Po włączeniu opcji „**Zachowuj dane logowania w pęku kluczy**” Winvela zapisuje hasła do SSH i SFTP oddzielnie.
- Aby użyć klucza, wybierz „**Klucz prywatny**” i kliknij „**Wybierz klucz…**”. Otwórz plik klucza prywatnego, zwykle w ukrytym folderze `~/.ssh`. Plik z rozszerzeniem `.pub` zawiera klucz publiczny. Jeśli klucz prywatny jest zaszyfrowany, wpisuj jego hasło przy każdym połączeniu. W profilu zapisywana jest tylko ścieżka do klucza. Winvela nie zapamiętuje hasła klucza.

Kliknij „**Połącz**”. Potwierdź odcisk SHA-256 klucza serwera u administratora za pośrednictwem zaufanego kanału. Wybierz „**Zapamiętaj i połącz**”, aby zaufać temu kluczowi dla SSH i SFTP pod tym samym adresem i na tym samym porcie. Jeśli klucz się zmieni, sprawdź nowy odcisk przed jego zaakceptowaniem. W razie wątpliwości anuluj połączenie.

W terminalu **SSH** Winvela czeka, aż serwer wyświetli pierwszy znak każdego wiersza, a kolejne znaki pokazuje od razu. Zdalny program może ukryć wpisywany tekst bez ostrzeżenia. Przed wpisaniem poufnych danych wyłącz podgląd przyciskiem z ikoną klawiatury na pasku narzędzi. Ustawienie dotyczy bieżącej sesji.

W **SFTP** kliknij dwukrotnie folder, aby go otworzyć. Naciśnij **⌘↑**, aby przejść poziom wyżej. Kliknij „**Wyślij**”, aby wybrać pliki i foldery na Macu i przesłać je do otwartego folderu na serwerze. Aby je pobrać, zaznacz elementy na serwerze, kliknij „**Pobierz**” i wybierz folder na Macu. Przytrzymaj **⌘**, aby zaznaczyć pojedyncze elementy, lub **Shift**, aby zaznaczyć zakres.

W obu kierunkach przesyłane są wszystkie podfoldery, również puste. Pomiń dowiązania symboliczne i pliki specjalne. Wybierz folder docelowy bez elementów o takich samych nazwach. Winvela nie nadpisuje istniejących danych. Możesz sprawdzać prędkość i czas pozostały do końca lub anulować przesyłanie.

## Praca z kilkoma pulpitami

Kliknij pływający przycisk, aby wyświetlić pasek narzędzi. Przeciągnij przycisk, aby go przesunąć. Ikona paska bocznego otwiera listę sesji i połączeń. Kliknij „**Ukryj**” lub przypnij pasek, aby zarezerwować dla niego miejsce nad pulpitem.

Włącz „**Otwieraj w osobnym oknie**”, aby przy kolejnych połączeniach przywracać rozmiar i położenie okna tego komputera. Aktywną sesję możesz przenosić między oknami bez ponownego łączenia. Po zamknięciu osobnego okna połączenie zostaje na liście sesji. Aby je zakończyć, kliknij „**Rozłącz**”. Zamknięcie aplikacji Winvela kończy wszystkie połączenia.

| Skrót | Działanie |
| --- | --- |
| ⌘N | Nowy komputer |
| ⌘⇧N | Nowy folder |
| ⌘O | Importuj pliki .rdp |
| ⌘S | Zachowaj |
| ⌘1 | Powrót do widoku „**Połączenia**” |
| ⌘F | Wyszukiwanie w terminalu SSH lub na liście zapisanych komputerów. W RDP i VNC wysłanie Ctrl+F |
| ⌘, | Otwarcie ustawień języka, schowka, uaktualnień i MCP |
| ⌘⇧B | Przypięcie lub ukrycie paska w RDP i VNC. Pokazanie lub ukrycie paska w SSH i SFTP |
| ⌘↑ | SFTP — Folder nadrzędny |
| ⌘↓ / ↩ | Otwarcie wybranego folderu na liście SFTP lub rozpoczęcie pobierania |
| ⌘R | Odświeżenie listy SFTP |
| ⌃⌘F | Włączenie lub wyłączenie trybu pełnoekranowego |

Przyciski **Win** i **Ctrl Alt Del** wysyłają odpowiednie skróty do systemu Windows. Kliknij ikonę klawiatury na pasku narzędzi. Wybierz „**Układ Maca**”, aby wpisywać znaki jak na Macu, lub „**Układ PC**”, aby system Windows interpretował naciśnięcia klawiszy zgodnie z własnym układem. Znacznik wyboru wskazuje aktywny tryb.

## Ekran i sieć

Opcja „**Dopasuj do okna**” zgłasza serwerowi dostępne wymiary w pikselach z uwzględnieniem skalowania Retina. Podczas zmiany wielkości okna Winvela skaluje obraz, po czym żąda nowej rozdzielczości, jeśli serwer obsługuje Display Control. Przy stałej rozdzielczości lub braku tej funkcji obraz zachowuje proporcje i mogą pojawić się marginesy.

Ustawienie „**Skala Windows**” niezależnie reguluje rozmiar tekstu i elementów sterujących. Przykładowo 150% odpowiada 144 DPI. Zapisz profil i połącz się ponownie.

W trybie „**Automatycznie (TCP + UDP)**” Winvela prosi o UDP obok TCP. Pasek pokazuje uzgodnione protokoły. Zasady serwera lub warunki sieciowe mogą ograniczyć połączenie do TCP. Dla porównania wybierz „**Tylko TCP**”, połącz się ponownie i powtórz tę samą czynność przy tej samej rozdzielczości. RTT mierzy czas przesyłania danych do serwera i z powrotem. Na opóźnienie między naciśnięciem klawisza a wyświetleniem kolejnej klatki wpływają też inne czynniki.

## Kopiowanie tekstu, obrazów i plików

Opcja „**Wspólny schowek**” jest domyślnie włączona. Użyj **⌘,**, aby ją wyłączyć lub sprawdzić stan kanału aktywnej sesji. Zdalny komputer może zezwalać na tekst i blokować pliki.

- **Z Maca do Windows** — Skopiuj dane na Macu, wybierz miejsce docelowe w sesji i naciśnij **⌘V** lub **Ctrl+V**. Pliki skopiuj w Finderze i wklej do folderu w Eksploratorze plików.
- **Z Windows na Maca** — Skopiuj dane w aktywnej sesji i wklej na Macu skrótem **⌘V**. W przypadku plików i folderów wybierz **Kopiuj** w Eksploratorze lub naciśnij **Ctrl+C**. Przed wklejeniem w Finderze poczekaj na komunikat „**Pliki gotowe**”. Wcześniej w schowku może być poprzedni element. Jeśli menu kontekstowe nie uruchomi przesyłania, spróbuj **Ctrl+C**.

Wskaźnik pokazuje szybkość i szacowany czas do końca. Przełączenie sesji, otwarcie ustawień, wyłączenie współdzielenia schowka lub skopiowanie innej rzeczy może anulować pobieranie. Zostaw miejsce na pliki tymczasowe i kopię docelową. Pliki od 4 GiB wymagają obsługi po stronie serwera. Ścieżka względna może mieć do 259 jednostek kodowych UTF-16. Dowiązania symboliczne, pliki specjalne i powtarzające się ścieżki nie są obsługiwane.

## Dźwięk i mikrofon

Początkowo wszystkie trzy przełączniki są wyłączone. Włącz odtwarzanie lub mikrofon w profilu komputera i połącz się ponownie. Mikrofon wymaga też zgody w macOS.

Aby zmieniać te ustawienia bez ponownego łączenia, przed połączeniem włącz „**Steruj dźwiękiem i mikrofonem w sesji**”. Oba kanały zostaną uzgodnione podczas logowania. Windows może nadal przesyłać dane audio po wyciszeniu dźwięku. Aby uniknąć tego ruchu, pozostaw wyłączone odtwarzanie i sterowanie w trakcie sesji.

## Winvela MCP

Wbudowany lokalny serwer MCP jest domyślnie wyłączony. Na zdalnym komputerze nie trzeba nic instalować. Pozostaw aplikację Winvela otwartą na tym samym Macu, na którym działa Codex.

**Ustawienia** (⌘,) → **Agenci AI** → **MCP…**

Najpierw włącz MCP, a następnie zaznacz tylko te zapisane profile, które chcesz udostępnić. Zacznij od jednego komputera testowego.

> Agent może wykonywać polecenia z uprawnieniami zdalnego użytkownika. Dostawca AI może otrzymać zrzuty ekranu, dane z terminala i nazwy plików. Zamknij poufne dokumenty. Hasła wpisuj tylko w aplikacji Winvela.

### Konfiguracja Codex

Korzystaj z narzędzi `winvela` w Codex i pozwól, aby Codex uruchamiał aplikację Winvela bezpośrednio z argumentem `--mcp`. Skrypt w języku Python lub skrypt powłoki może uniemożliwić weryfikację klienta Codex. Wtedy opcja **Zawsze zezwalaj** będzie niedostępna.

Wybierz jedną metodę. W aplikacji Winvela kliknij **Codex** → **Kopiuj**. Dodaj blok do pliku `~/.codex/config.toml` lub zaktualizuj istniejącą sekcję, aby jej nie powielać. Przykład zakłada instalację w folderze Aplikacje.

```toml
[mcp_servers.winvela]
command = "/Applications/Winvela.app/Contents/MacOS/Winvela"
args = ["--mcp"]
```

Jeśli masz Codex CLI, zamiast edytować plik możesz wykonać pierwsze polecenie w Terminalu. Drugie sprawdza obie konfiguracje. Po przeniesieniu aplikacji dostosuj ścieżkę.

```sh
codex mcp add winvela -- /Applications/Winvela.app/Contents/MacOS/Winvela --mcp
codex mcp get winvela
```

**Po konfiguracji i każdej aktualizacji aplikacji Winvela** otwórz ją, całkowicie zamknij aplikację, w której używasz Codex (⌘Q), i uruchom ją ponownie. Jeśli używasz Codex CLI, zakończ jego działanie i uruchom go ponownie w Terminalu. Sprawdź, czy na liście `/mcp` widnieje `winvela`.

Dla innych klientów MCP skopiuj konfigurację **JSON** z aplikacji Winvela. [Codex MCP ↗](https://developers.openai.com/codex/mcp/)

### Pierwszy test i uprawnienia

> Pokaż udostępnione profile i aktywne sesje Winvela. Nie nawiązuj połączeń ani nie proś o sterowanie.

Zatwierdzaj tylko własne żądania. Kliknij **Zezwól** w aplikacji Winvela w ciągu 55 sekund. Nazwa klienta nie jest weryfikowana. Kilka czatów może korzystać z jednego procesu i mieć wspólny dostęp do listy.

Połączenie może przerwać pracę przy komputerze. Sprawdź tożsamość serwera w aplikacji Winvela. Oddzielnie zezwól na sterowanie jedną widoczną sesją. W tym czasie Winvela nie pyta o zgodę przy każdej czynności.

**Zawsze zezwalaj** zapamiętuje decyzję dla zweryfikowanego klienta również po ponownym uruchomieniu. Lista dotyczy bieżącego wyboru. Łączenie i sterowanie są zapisywane osobno dla każdego profilu. Zgoda obejmuje wszystkie czaty tego klienta. Ręczne zatrzymanie sterowania usuwa odpowiednie uprawnienie. W ustawieniach MCP wybierz **Resetuj uprawnienia**, aby usunąć wszystkie decyzje.

Otwórz pusty dokument w testowej sesji RDP i pozostaw okno widoczne. Jeśli masz kilka otwartych sesji, podaj nazwę tej, której chcesz użyć.

> Poproś o sterowanie moją testową sesją RDP. Opisz aktywne okno i od razu oddaj sterowanie. Niczego nie wpisuj ani nie klikaj.

Poczekaj na zakończenie przesyłania plików przez schowek RDP. Synchronizacja jest wstrzymana podczas sterowania. W pomocy zdalnej wybierz otwartą sesję i uzyskaj osobną zgodę użytkownika Windows na sterowanie.

Kliknij **MCP** na pasku menu macOS lub wybierz **Winvela → Zatrzymaj sterowanie przez MCP**. Sesja pozostanie otwarta. Nie cofa już wysłanych poleceń. Zgoda wygasa po 5 minutach bezczynności lub najpóźniej po 15 minutach. Wyłącz MCP, aby odebrać również dostęp do listy.

### 14 narzędzi MCP

Najpierw użyj jednego z dwóch narzędzi do wyświetlania list. Połączenie wymaga `profileId`, a działania w sesji wymagają `sessionId`. Ostatnich osiem narzędzi wymaga sterowania.

| Narzędzie | Protokół | Działanie |
| --- | --- | --- |
| `winvela_list_connections` | RDP, VNC, SSH, SFTP | Wyświetla udostępnione profile i protokoły |
| `winvela_list_sessions` | Wszystkie | Podaje sesje i ich stan |
| `winvela_session_stats` | Wszystkie | Odczytuje dostępne dane o transporcie, opóźnieniu i ekranie |
| `winvela_request_connection` | RDP, VNC, SSH, SFTP | Prosi o połączenie z zapisanego profilu |
| `winvela_request_control` | Wszystkie | Prosi o tymczasowe sterowanie |
| `winvela_release_control` | Wszystkie | Oddaje sterowanie bez rozłączania |
| `winvela_screenshot` | RDP, VNC, Pomoc zdalna | Przechwytuje tylko pulpit zdalny, do 1600 pikseli na dłuższym boku |
| `winvela_mouse` | RDP, VNC, Pomoc zdalna | Przesuwa wskaźnik, klika, przeciąga lub przewija za pomocą `frameId` i współrzędnych ostatniego zrzutu |
| `winvela_type_text` | RDP, VNC, Pomoc zdalna, SSH | Wpisuje tekst na pulpicie lub w SSH |
| `winvela_key` | RDP, VNC, Pomoc zdalna, SSH | Wysyła klawisz lub skrót, w tym Enter |
| `winvela_terminal` | SSH | Czyta widoczne wiersze SSH |
| `winvela_sftp_list` | SFTP | Wyświetla do 100 zdalnych elementów na stronie |
| `winvela_sftp_open` | SFTP | Otwiera zdalny folder |
| `winvela_sftp_transfer` | SFTP | Prosi o wysłanie lub pobranie. Lokalne pliki lub miejsce docelowe wybierasz na Macu |

### Rozwiązywanie problemów

Jeśli brakuje narzędzi lub pojawia się błąd `Transport closed`, sprawdź ścieżkę do aplikacji Winvela poleceniem `codex mcp get winvela` i uruchom ponownie klienta Codex. Jeśli brakuje komputera, sprawdź zapisany profil i zaznaczenie. Przywróć okno sesji i zamknij lokalne okna dialogowe. Po upływie limitu ponów żądanie.

Aby usunąć wpis z Codex, wykonaj `codex mcp remove winvela`.

[Dokumentacja techniczna (EN)](../mcp.md)

## Uaktualnianie Winvela

Gdy Winvela jest uruchomiona, raz dziennie sprawdza dostępność stabilnych wersji w serwisie GitHub. W oknie „**Ustawienia**” (⌘,) wyłącz „**Automatyczne sprawdzanie**”, aby wyłączyć sprawdzanie w tle. W dowolnej chwili możesz wybrać **Winvela** → **Sprawdź uaktualnienia…**

Automatyczny monit pojawia się po powrocie do widoku „**Połączenia**”, gdy nie ma otwartych sesji ani niezapisanych zmian profilu. Jeśli autor dodał opis wersji, można go przewijać w oknie uaktualnienia i przeczytać w języku oryginału.

Wybierz „**Później**”, aby odłożyć uaktualnienie, lub „**Zainstaluj przy zamykaniu**”, aby pobrać i sprawdzić nową wersję. Poczekaj na komunikat o gotowości. Aby anulować przygotowane uaktualnienie, otwórz jego pozycję w menu Winvela i wybierz „**Anuluj uaktualnienie**”.

Zakończ sesje i zamknij aplikację w zwykły sposób. Nowa wersja otworzy się przy następnym uruchomieniu. W razie problemów sprawdź, czy Winvela znajduje się w folderze Aplikacje i czy masz uprawnienia do zapisu. Własna kompilacja wymaga uaktualnienia podpisanego tą samą tożsamością.

## Dane lokalne

Profile, nazwy kont, ustawienia i odciski certyfikatów RDP i kluczy serwerów SSH znajdują się w `~/Library/Application Support/Winvela/`. Położenie okien jest zapisywane w domenie preferencji `local.winvela.rdp`. Wbudowana usługa Winvela Access zapisuje hasła w pęku kluczy macOS. Monit pęku kluczy dotyczy lokalnych danych logowania. Weryfikacja certyfikatu dotyczy tożsamości zdalnego komputera.
