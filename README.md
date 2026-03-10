# ExportGPT (Windows, one-click)

Готово под ваш сценарий: **вставил одну команду в PowerShell, нажал Enter, всё автоматически**.

## Запуск (одна команда)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\export_chats_by_topic.ps1
```

> Важно: не вставляйте текст с `+` в начале строк (это был diff-патч), запускается именно команда выше.

## Что делает автоматически

- Ищет `conversations.json` в `C:\Users\<USER>\Downloads\conversations.json`.
- Если файла нет, пытается найти его автоматически:
  - как отдельный `conversations.json` в `Downloads`;
  - или в свежем ZIP-экспорте (по маске `chatgpt/export/data`) и распаковывает во временную папку.
- Автоматически создаёт папку `C:\Users\<USER>\Desktop\ExportGPT`.
- Складывает туда все чаты в Markdown, разложив по темам: `coding`, `work`, `study`, `life`, `other`.

## Запуск двойным кликом

Есть файл `ExportGPT.cmd` — просто двойной клик в Проводнике Windows.

## Параметры (необязательно)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\export_chats_by_topic.ps1 -InputFile "D:\Data\conversations.json"
powershell -NoProfile -ExecutionPolicy Bypass -File .\export_chats_by_topic.ps1 -OutputDir "D:\Backup\ExportGPT"
powershell -NoProfile -ExecutionPolicy Bypass -File .\export_chats_by_topic.ps1 -DryRun
```
