param(
    [string]$InputFile = "$HOME\Downloads\conversations.json",
    [string]$OutputDir = "$HOME\Desktop\ExportGPT",
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$TopicKeywords = @{
    coding = @('python','javascript','typescript','code','bug','api','sql','git','программ','код','скрипт')
    work   = @('meeting','project','report','client','deadline','задач','отчет','клиент','проект')
    study  = @('learn','lesson','homework','exam','course','study','обуч','урок','экзам','курс')
    life   = @('health','travel','recipe','family','sport','путеше','здоров','семь','рецепт')
}

function Convert-ToSlug {
    param(
        [string]$Text,
        [int]$MaxLen = 80
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return 'untitled' }
    $slug = $Text.ToLowerInvariant()
    $slug = [regex]::Replace($slug, '[^\p{L}\p{N}\s-]', '')
    $slug = [regex]::Replace($slug, '[\s_-]+', '-')
    $slug = $slug.Trim('-')
    if ($slug.Length -gt $MaxLen) {
        $slug = $slug.Substring(0, $MaxLen).Trim('-')
    }
    if ([string]::IsNullOrWhiteSpace($slug)) { return 'untitled' }
    return $slug
}

function Convert-Timestamp {
    param($Timestamp)

    if ($null -eq $Timestamp -or $Timestamp -eq '') { return 'unknown-date' }
    try {
        $seconds = [double]$Timestamp
        return [DateTimeOffset]::FromUnixTimeSeconds([int64][Math]::Floor($seconds)).ToLocalTime().ToString('yyyy-MM-dd')
    }
    catch {
        return 'unknown-date'
    }
}

function Get-MessageText {
    param($Content)

    if ($null -eq $Content) { return '' }

    if ($Content.parts -is [System.Collections.IEnumerable]) {
        $parts = @()
        foreach ($part in $Content.parts) {
            if ($part -is [string] -and -not [string]::IsNullOrWhiteSpace($part)) {
                $parts += $part.Trim()
            }
        }
        return ($parts -join "`n")
    }

    if ($Content.text -is [string]) {
        return $Content.text.Trim()
    }

    return ''
}

function Get-Topic {
    param([string]$Text)

    $lower = $Text.ToLowerInvariant()
    $scores = @{}

    foreach ($topic in $TopicKeywords.Keys) {
        $score = 0
        foreach ($keyword in $TopicKeywords[$topic]) {
            $score += ([regex]::Matches($lower, [regex]::Escape($keyword))).Count
        }
        $scores[$topic] = $score
    }

    $best = 'other'
    $bestScore = 0
    foreach ($topic in $scores.Keys) {
        if ($scores[$topic] -gt $bestScore) {
            $best = $topic
            $bestScore = $scores[$topic]
        }
    }

    return $best
}

function Convert-ConversationToMarkdown {
    param($Title, $ConversationId, $Messages)

    $lines = @("# $Title", '', "- Conversation ID: `$ConversationId`", '')

    foreach ($msg in $Messages) {
        $datePart = Convert-Timestamp -Timestamp $msg.create_time
        $lines += "## $($msg.role) ($datePart)"
        $lines += ''
        $lines += $msg.content
        $lines += ''
    }

    return ($lines -join "`n") + "`n"
}

function Resolve-InputFile {
    param([string]$PreferredPath)

    if (Test-Path -LiteralPath $PreferredPath) {
        return (Resolve-Path -LiteralPath $PreferredPath).Path
    }

    $downloadsDir = Join-Path $HOME 'Downloads'

    $jsonCandidate = Get-ChildItem -LiteralPath $downloadsDir -File -Filter 'conversations.json' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if ($jsonCandidate) {
        return $jsonCandidate.FullName
    }

    $zipCandidate = Get-ChildItem -LiteralPath $downloadsDir -File -Filter '*.zip' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'chatgpt|export|data' } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1

    if ($zipCandidate) {
        $extractDir = Join-Path $downloadsDir 'ExportGPT_temp'
        if (Test-Path -LiteralPath $extractDir) {
            Remove-Item -LiteralPath $extractDir -Recurse -Force
        }
        New-Item -ItemType Directory -Path $extractDir -Force | Out-Null
        Expand-Archive -LiteralPath $zipCandidate.FullName -DestinationPath $extractDir -Force

        $fromZip = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter 'conversations.json' -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($fromZip) {
            return $fromZip.FullName
        }
    }

    return $null
}

$resolvedInput = Resolve-InputFile -PreferredPath $InputFile
if ([string]::IsNullOrWhiteSpace($resolvedInput)) {
    Write-Error "Автоматически не найден conversations.json. Положите файл в $HOME\Downloads\conversations.json или передайте -InputFile."
    exit 2
}
$InputFile = $resolvedInput

if (-not $DryRun) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$conversations = Get-Content -LiteralPath $InputFile -Encoding UTF8 -Raw | ConvertFrom-Json
if ($conversations -isnot [System.Collections.IEnumerable]) {
    throw 'Ожидался массив объектов в conversations.json'
}

$exported = 0
$skipped = 0

foreach ($conv in $conversations) {
    if ($null -eq $conv.mapping) {
        $skipped++
        continue
    }

    $messages = @()
    foreach ($nodeProp in $conv.mapping.PSObject.Properties) {
        $node = $nodeProp.Value
        if ($null -eq $node.message) { continue }

        $role = $node.message.author.role
        $content = Get-MessageText -Content $node.message.content
        if ([string]::IsNullOrWhiteSpace($role) -or [string]::IsNullOrWhiteSpace($content)) { continue }

        $messages += [PSCustomObject]@{
            role        = [string]$role
            content     = [string]$content
            create_time = $node.message.create_time
        }
    }

    if ($messages.Count -eq 0) {
        $skipped++
        continue
    }

    $messages = $messages | Sort-Object @{Expression={ if ($null -eq $_.create_time) { [double]::PositiveInfinity } else { [double]$_.create_time } }}

    $joined = ($messages | ForEach-Object { $_.content }) -join "`n"
    $topic = Get-Topic -Text $joined

    $title = if ([string]::IsNullOrWhiteSpace($conv.title)) { 'Untitled chat' } else { [string]$conv.title }
    $convId = if ([string]::IsNullOrWhiteSpace($conv.id)) { 'unknown-id' } else { [string]$conv.id }

    $datePart = Convert-Timestamp -Timestamp $messages[0].create_time
    $fileName = "{0}-{1}-{2}.md" -f $datePart, (Convert-ToSlug -Text $title), (Convert-ToSlug -Text $convId -MaxLen 24)
    $target = Join-Path -Path (Join-Path -Path $OutputDir -ChildPath $topic) -ChildPath $fileName

    if ($DryRun) {
        Write-Host "[DRY RUN] $target"
        $exported++
        continue
    }

    New-Item -ItemType Directory -Path (Split-Path -Path $target -Parent) -Force | Out-Null
    $md = Convert-ConversationToMarkdown -Title $title -ConversationId $convId -Messages $messages
    Set-Content -LiteralPath $target -Value $md -Encoding UTF8
    $exported++
}

Write-Host "Готово. Экспортировано: $exported, пропущено: $skipped"
Write-Host "Источник: $InputFile"
if (-not $DryRun) {
    Write-Host "Папка выгрузки: $OutputDir"
}
