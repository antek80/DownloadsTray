# Downloads Tray

Szybki dostęp do ostatnich pobrań z paska zadań Windows 11. Kliknij strzałkę przy zegarze, zaznacz pliki i przeciągnij je do folderu lub załącz do wiadomości. Możesz też kliknąć ikonę kopiowania obok licznika i wkleić pliki przez **Ctrl+V**.

![Panel Pobrane z trzema zaznaczonymi plikami i przyciskiem kopiowania](docs/panel.png)

![Potwierdzenie przeniesienia zaznaczonych plików do Kosza](docs/confirm.png)

## Instalacja na Windows 11 x64

**[Pobierz instalator EXE](https://github.com/antek80/DownloadsTray/releases/download/v1.0.3/DownloadsTray-Setup-1.0.3-x64.exe)** i uruchom go. Instalacja obejmuje tylko bieżące konto. PowerShell jest już w pakiecie. Autostart można włączyć w instalatorze lub menu aplikacji. Instalator jest niepodpisany, więc Windows może ostrzec przed uruchomieniem lub je zablokować.

Aby usunąć wersję z instalatora, otwórz **Ustawienia → Aplikacje → Zainstalowane aplikacje → Downloads Tray → Odinstaluj**.

## Uruchomienie z kodu źródłowego

Aplikacja wymaga Windows 11 i [PowerShell 7.2 lub nowszego](https://github.com/PowerShell/PowerShell/releases) z poleceniem `pwsh`. Interfejs jest dostępny po polsku i angielsku i korzysta z WPF, Windows Forms oraz systemowych ikon Segoe Fluent Icons.

1. [Pobierz ZIP](https://github.com/antek80/DownloadsTray/archive/refs/heads/main.zip) i rozpakuj go w folderze, w którym chcesz zachować aplikację.
2. Otwórz terminal w katalogu zawierającym ten plik README.
3. Zbuduj moduł podglądu dokumentów systemowym kompilatorem .NET Framework i uruchom aplikację.

```powershell
pwsh -NoProfile -File .\installer\BuildPreview.ps1
pwsh -NoProfile -STA -File .\app\DownloadsTray.ps1
```

Aby uruchomić ją w tle z PowerShell 7, użyj poniższego polecenia.

```powershell
Start-Process pwsh -WindowStyle Hidden -ArgumentList '-NoProfile -STA -WindowStyle Hidden -File ".\app\DownloadsTray.ps1"'
```

Jeśli Windows ukryje ikonę, rozwiń obszar powiadomień i przeciągnij strzałkę pobierania obok zegara. Kliknij prawym przyciskiem ikonę przy zegarze lub nagłówek listy. W tym menu możesz włączyć start przy logowaniu i wyłączyć krótkie podglądy nazw plików. Ponowne uruchomienie skryptu otwiera listę istniejącej instancji.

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
pwsh -NoProfile -STA -File .\tests\Smoke.ps1
```

Testy korzystają z plików tymczasowych. Sprawdzają zaznaczanie, odświeżanie listy, format danych schowka i grupowanie plików do przeciągnięcia. Zastępują zapis do schowka i docelową operację przeciągania funkcjami testowymi. Opcja `-Render` odświeża zrzut w `docs/panel.png` na przykładowych danych.

Logika znajduje się w [app/DownloadsTray.ps1](app/DownloadsTray.ps1), a widoki w plikach XAML w tym samym katalogu. Zgłoszenia błędów i pull requesty są mile widziane. Przed wysłaniem zrzutu ekranu lub logu usuń prywatne nazwy i ścieżki.

## Usunięcie wersji uruchomionej ze źródeł

Wyłącz **Uruchamiaj przy logowaniu**, wybierz **Zakończ** i usuń katalog aplikacji. Pliki w folderze Pobrane pozostaną na miejscu.

## Podpis cyfrowy

Wydanie 1.0.3 pozostaje niepodpisane. Przygotowujemy integrację z SignPath Foundation. [Zasady podpisywania kodu](CODE_SIGNING.md).

## Licencja

Cały kod projektu jest udostępniony na [licencji MIT](LICENSE).
