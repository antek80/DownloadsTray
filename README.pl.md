# Downloads Tray

Szybki dostęp do ostatnich pobrań z paska zadań Windows 11. Kliknij strzałkę przy zegarze, zaznacz pliki i przeciągnij je do folderu lub załącz do wiadomości. Możesz też kliknąć ikonę kopiowania obok licznika i wkleić pliki przez **Ctrl+V**.

![Panel Pobrane z trzema zaznaczonymi plikami i przyciskiem kopiowania](docs/panel.png)

![Potwierdzenie przeniesienia zaznaczonych plików do Kosza](docs/confirm.png)

## Instalacja na Windows 11 x64

**[Pobierz instalator EXE](https://github.com/antek80/DownloadsTray/releases/download/v1.0.3/DownloadsTray-Setup-1.0.3-x64.exe)** i uruchom go. Instalacja obejmuje tylko bieżące konto. Opublikowane wydanie 1.0.3 zawiera PowerShell. Od wersji 1.0.4 aplikacja korzysta z systemowego .NET Framework i WPF. Autostart można włączyć w instalatorze lub menu aplikacji. Instalator jest niepodpisany, więc Windows może ostrzec przed uruchomieniem lub je zablokować.

Aby usunąć wersję z instalatora, otwórz **Ustawienia → Aplikacje → Zainstalowane aplikacje → Downloads Tray → Odinstaluj**.

## Uruchomienie z kodu źródłowego

Aplikacja jest napisana w C# i działa w Windows 11 x64. Do zbudowania programu potrzebujesz PowerShell 7.2 lub nowszego. Skrypt korzysta z kompilatora .NET Framework dołączonego do systemu. Uruchom w katalogu repozytorium poniższe polecenia.

```powershell
pwsh -NoProfile -File .\installer\Compile.ps1 -Tests
.\app\DownloadsTray.exe
```

Język możesz wybrać opcją `-pl` lub `-en`. Instalator zbudujesz poleceniem `pwsh -NoProfile -File .\installer\Build.ps1` po zainstalowaniu Inno Setup 6.7.4. Wynik trafi do katalogu `dist`.

Program ma tylko ikonę w obszarze powiadomień. Od wersji 1.0.4 przy pierwszej rejestracji ikony próbuje umieścić ją przy zegarze i zapamiętuje jej identyfikator w pliku tray-entry.txt. Późniejsze ręczne przeniesienie ikony pozostaje w mocy. Jeśli Windows ukryje ikonę, przeciągnij ją z menu ukrytych ikon obok zegara.

Kliknij prawym przyciskiem ikonę przy zegarze lub nagłówek listy. W tym menu możesz włączyć start przy logowaniu i wyłączyć krótkie podglądy nazw plików. Ponowne uruchomienie programu otwiera listę istniejącej instancji.

## Obsługa

| Czynność | Jak to zrobić |
| --- | --- |
| Zmień folder | W panelu naciśnij **Shift+F10** albo kliknij prawym przyciskiem ikonę przy zegarze i wybierz **Wybierz folder…**. Opcja **Przywróć Pobrane** przywraca domyślną listę. Ustawienia przeglądarki pozostają bez zmian. |
| Przewijaj listę | Użyj kółka myszy, paska przewijania, strzałek, Page Up, Page Down, Home lub End. Pliki pozostają zaznaczone podczas przewijania. |
| Sortuj listę | Kliknij prawym przyciskiem ikonę przy zegarze lub nagłówek panelu i wybierz **Sortowanie**. Datę, nazwę, rozmiar i rozszerzenie można sortować w obu kierunkach. Trwające pobrania pozostają u góry. |
| Podejrzyj plik | Najedź na miniaturę, aby ją powiększyć. Kliknij oko lub zaznacz jeden plik i naciśnij **Spację**. Zamknij podgląd klawiszem **Esc**. |
| Przenieś zaznaczone pliki do Kosza | Kliknij kosz lub naciśnij **Delete** i potwierdź listę. Funkcja obejmuje ukończone pliki na lokalnych dyskach stałych. Pomija łącza i pliki zastępcze w chmurze. |
| Otwórz plik | Kliknij nazwę, gdy nic nie jest zaznaczone. Dla niektórych typów, np. programów, otworzy się folder z zaznaczonym plikiem. |
| Pokaż w Eksploratorze | Kliknij folder po prawej stronie wiersza. |
| Zaznacz kilka plików | Użyj pól wyboru lub **Ctrl + klik**. Po pierwszym zaznaczeniu możesz klikać kolejne nazwy. |
| Zaznacz zakres | Zaznacz pierwszy plik i kliknij ostatni z wciśniętym **Shift**. |
| Zaznacz wszystkie widoczne gotowe pliki | **Ctrl+A** |
| Skopiuj zaznaczone pliki | Ikona dwóch kartek lub **Ctrl+C**. Wklej w miejscu docelowym przez **Ctrl+V**. |
| Przeciągnij grupę | Chwyć nazwę lub ikonę jednego z zaznaczonych plików. Domyślna operacja to kopiowanie. |
| Przenieś do folderu | Przytrzymaj **Shift** przed rozpoczęciem przeciągania. Miejsce docelowe musi obsługiwać przenoszenie. |
| Wyczyść wybór lub zamknij panel | **Esc** |

## Jak działa

W wersji ze źródeł kliknij prawym przyciskiem ikonę obok zegara i wybierz **Postęp z przeglądarki**. Lista i krótkie powiadomienie pokazują procent, przybliżony czas do końca i prędkość. Po zatrzymaniu transferu oszacowanie znika. Gdy rozmiar jest nieznany, zobaczysz pobrany rozmiar i prędkość.

Opcja jest domyślnie wyłączona. Dla aktywnych plików .crdownload aplikacja sprawdza lokalne dzienniki shared_proto_db w standardowych profilach Vivaldi, Chrome, Edge i Brave. Dopasowuje ścieżkę i czas pobierania. Nie odczytuje historii stron ani nie wysyła danych. Dostępność informacji zależy od wersji i trybu pracy przeglądarki. Ustawienie jest zapisywane w %LOCALAPPDATA%\DownloadsTray\browser-progress.

Aplikacja lokalnie sprawdza wybrany folder (domyślnie Pobrane) i pokazuje jednocześnie do ośmiu plików w wybranej kolejności. Widzi również pliki skopiowane do tego folderu. Pliki w innych lokalizacjach pozostają poza listą. Żółta kropka oznacza wykrycie pliku tymczasowego, np. `.crdownload` lub `.part`. Zielona sygnalizuje nowy gotowy plik. Rozpoznawanie pobierania zależy od sposobu zapisu używanego przez przeglądarkę.

Podgląd wyświetla do 32 768 znaków tekstu lub obraz w formacie obsługiwanym przez zainstalowane kodeki Windows. Na liście i w powiadomieniach zobaczysz miniatury obrazów, pierwszej strony PDF i podglądy zapisane w plikach PPTX i DOCX. Bez osadzonej miniatury aplikacja spróbuje pokazać tekst z pierwszego slajdu lub początku dokumentu. Miniatury powstają lokalnie w tle. Aplikacja pomija przy tym pliki powyżej 64 MB, ścieżki UNC, łącza i pliki dostępne tylko w chmurze. Przy nieobsługiwanych formatach wyświetla informacje o pliku. Kolejność sortowania zapisuje w %LOCALAPPDATA%\DownloadsTray\sort.txt. Ścieżkę wybranego folderu aplikacja zapisuje w %LOCALAPPDATA%\DownloadsTray\folder.txt.

Program nie wymaga konta ani serwera. Korzysta z systemowego schowka po wybraniu kopiowania. Ustawienie podglądu zapisuje w pliku `app/bez-podgladu`, a ewentualny zapis błędu w `app/blad.txt`. Włączenie autostartu dodaje skrót bieżącego użytkownika do folderu Autostart.

## Testy i rozwój

```powershell
pwsh -NoProfile -File .\tests\Smoke.ps1 -Ui pl
pwsh -NoProfile -File .\tests\Smoke.ps1 -Ui en
```

Testy korzystają z plików tymczasowych. Sprawdzają między innymi podglądy, postęp pobierania, zaznaczanie, format danych schowka i grupowanie plików do przeciągnięcia. Pozostawiają schowek i pliki użytkownika bez zmian.

Punkt wejścia znajduje się w [app/Tray.cs](app/Tray.cs). Widoki XAML z tego samego katalogu są osadzane w EXE. Zgłoszenia błędów i pull requesty są mile widziane. Przed wysłaniem zrzutu ekranu lub logu usuń prywatne nazwy i ścieżki.

## Usunięcie wersji uruchomionej ze źródeł

Wyłącz **Uruchamiaj przy logowaniu**, wybierz **Zakończ** i usuń katalog aplikacji. Pliki w folderze Pobrane pozostaną na miejscu.

## Podpis cyfrowy

Wydanie 1.0.3 pozostaje niepodpisane. Przygotowujemy integrację z SignPath Foundation. [Zasady podpisywania kodu](CODE_SIGNING.md).

## Licencja

Cały kod projektu jest udostępniony na [licencji MIT](LICENSE).
