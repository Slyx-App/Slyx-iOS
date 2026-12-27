// Copyright (C) 2026 YAi. All rights reserved.
import Foundation

enum L10n {
    static func t(_ key: String, _ lang: String) -> String {
        table[lang]?[key] ?? table["en"]?[key] ?? key
    }

    private static let table: [String: [String: String]] = [
        "ru": ru, "en": en, "de": de, "uk": uk,
    ]

    private static let ru: [String: String] = [
        "who": "Кто смотрит?", "guest": "Гость", "settings": "Настройки", "add": "Добавить",
        "home": "Главная", "live": "Эфир", "guide": "Программа", "movies": "Фильмы", "series": "Сериалы",
        "search": "Поиск", "sources": "Источники", "profiles": "Профили", "continue": "Продолжить просмотр",
        "empty": "Здесь пока ничего нет.", "needSource": "Добавьте плейлист, чтобы начать просмотр.",
        "check": "Проверить", "save": "Сохранить", "cancel": "Отмена", "delete": "Удалить",
        "refresh": "Обновить сейчас", "enabled": "Включён", "m3u": "M3U", "xtream": "Xtream", "stalker": "Stalker",
        "url": "Ссылка", "file": "Файл", "login": "Логин", "password": "Пароль", "mac": "MAC",
        "portal": "Адрес портала", "server": "Адрес сервера", "name": "Название", "error": "Ошибка",
        "favorites": "Избранное", "recent": "Недавние", "all": "Все каналы", "archive": "Архив",
        "player": "Плеер", "audio": "Звук", "subs": "Субтитры", "aspect": "Формат кадра",
        "lock": "Блокировка", "sleep": "Таймер сна", "retry": "Повторить", "wifi": "Только по Wi-Fi",
        "parental": "Родительский контроль", "pin": "PIN", "language": "Язык", "theme": "Тема",
        "classic": "Классика", "vizo": "VIZO", "full": "Full", "lite": "Lite", "export": "Сохранить источники в файл",
        "import": "Загрузить источники из файла", "log": "Журнал ошибок", "radio": "Радио", "local": "На устройстве",
        "next": "Следующая серия", "watched": "Просмотрено", "days": "Дней хранить", "model": "Модель приставки",
    ]

    private static let en: [String: String] = [
        "who": "Who is watching?", "guest": "Guest", "settings": "Settings", "add": "Add",
        "home": "Home", "live": "Live", "guide": "Guide", "movies": "Movies", "series": "Series",
        "search": "Search", "sources": "Sources", "profiles": "Profiles", "continue": "Keep watching",
        "empty": "There’s nothing here yet.", "needSource": "Add a playlist to start watching.",
        "check": "Check", "save": "Save", "cancel": "Cancel", "delete": "Delete",
        "refresh": "Refresh now", "enabled": "On", "m3u": "M3U", "xtream": "Xtream", "stalker": "Stalker",
        "url": "Link", "file": "File", "login": "Login", "password": "Password", "mac": "MAC",
        "portal": "Portal address", "server": "Server address", "name": "Name", "error": "Error",
        "favorites": "Favourites", "recent": "Recent", "all": "All channels", "archive": "Archive",
        "player": "Player", "audio": "Audio", "subs": "Subtitles", "aspect": "Aspect",
        "lock": "Lock", "sleep": "Sleep timer", "retry": "Retry", "wifi": "Wi-Fi only",
        "parental": "Parental control", "pin": "PIN", "language": "Language", "theme": "Theme",
        "classic": "Classic", "vizo": "VIZO", "full": "Full", "lite": "Lite", "export": "Save sources to a file",
        "import": "Load sources from a file", "log": "Error log", "radio": "Radio", "local": "On this device",
        "next": "Next episode", "watched": "Watched", "days": "Days to keep", "model": "Set-top model",
    ]

    private static let de: [String: String] = [
        "who": "Wer schaut?", "guest": "Gast", "settings": "Einstellungen", "add": "Hinzufügen",
        "home": "Start", "live": "Live", "guide": "Programm", "movies": "Filme", "series": "Serien",
        "search": "Suche", "sources": "Quellen", "profiles": "Profile", "continue": "Weiterschauen",
        "empty": "Hier ist noch nichts.", "needSource": "Fügen Sie eine Wiedergabeliste hinzu.",
        "check": "Prüfen", "save": "Speichern", "cancel": "Abbrechen", "delete": "Löschen",
        "refresh": "Jetzt aktualisieren", "enabled": "An", "m3u": "M3U", "xtream": "Xtream", "stalker": "Stalker",
        "url": "Link", "file": "Datei", "login": "Login", "password": "Passwort", "mac": "MAC",
        "portal": "Portaladresse", "server": "Serveradresse", "name": "Name", "error": "Fehler",
        "favorites": "Favoriten", "recent": "Zuletzt", "all": "Alle Sender", "archive": "Archiv",
        "player": "Player", "audio": "Ton", "subs": "Untertitel", "aspect": "Bildformat",
        "lock": "Sperre", "sleep": "Schlaf-Timer", "retry": "Erneut", "wifi": "Nur über WLAN",
        "parental": "Kindersicherung", "pin": "PIN", "language": "Sprache", "theme": "Thema",
        "classic": "Klassik", "vizo": "VIZO", "full": "Full", "lite": "Lite", "export": "Quellen in Datei speichern",
        "import": "Quellen aus Datei laden", "log": "Fehlerprotokoll", "radio": "Radio", "local": "Auf dem Gerät",
        "next": "Nächste Folge", "watched": "Gesehen", "days": "Tage behalten", "model": "Receiver-Modell",
    ]

    private static let uk: [String: String] = [
        "who": "Хто дивиться?", "guest": "Гість", "settings": "Налаштування", "add": "Додати",
        "home": "Головна", "live": "Ефір", "guide": "Програма", "movies": "Фільми", "series": "Серіали",
        "search": "Пошук", "sources": "Джерела", "profiles": "Профілі", "continue": "Продовжити перегляд",
        "empty": "Тут поки нічого немає.", "needSource": "Додайте плейлист, щоб почати перегляд.",
        "check": "Перевірити", "save": "Зберегти", "cancel": "Скасувати", "delete": "Видалити",
        "refresh": "Оновити зараз", "enabled": "Увімкнено", "m3u": "M3U", "xtream": "Xtream", "stalker": "Stalker",
        "url": "Посилання", "file": "Файл", "login": "Логін", "password": "Пароль", "mac": "MAC",
        "portal": "Адреса порталу", "server": "Адреса сервера", "name": "Назва", "error": "Помилка",
        "favorites": "Обране", "recent": "Нещодавні", "all": "Усі канали", "archive": "Архів",
        "player": "Плеєр", "audio": "Звук", "subs": "Субтитри", "aspect": "Формат кадру",
        "lock": "Блокування", "sleep": "Таймер сну", "retry": "Повторити", "wifi": "Лише через Wi-Fi",
        "parental": "Батьківський контроль", "pin": "PIN", "language": "Мова", "theme": "Тема",
        "classic": "Класика", "vizo": "VIZO", "full": "Full", "lite": "Lite", "export": "Зберегти джерела у файл",
        "import": "Завантажити джерела з файлу", "log": "Журнал помилок", "radio": "Радіо", "local": "На пристрої",
        "next": "Наступна серія", "watched": "Переглянуто", "days": "Скільки днів зберігати", "model": "Модель приставки",
    ]
}
