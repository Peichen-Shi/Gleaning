param([string] $FilePath, [switch] $LibraryOnly)

$ErrorActionPreference = 'Stop'
$githubRemote = 'https://github.com/Peichen-Shi/Gleaning.git'
$siteUrl = 'https://gleaning-cda.pages.dev'
$utf8 = [Text.UTF8Encoding]::new($false)

function Read-Article([string] $Path) {
    $file = Get-Item -LiteralPath $Path
    if ($file.PSIsContainer -or $file.Extension -ne '.md') {
        throw '请选择一个 .md 文件。'
    }
    $body = [IO.File]::ReadAllText($file.FullName).Replace("`r`n", "`n").Trim()
    $body = [regex]::Replace($body, '\A---[ \t]*\n[\s\S]*?\n---[ \t]*(?:\n|$)', '').Trim()
    $heading = [regex]::Match($body, '\A# +(.+?)(?:\n|$)')
    $title = $file.BaseName
    if ($heading.Success) {
        $title = $heading.Groups[1].Value.Trim()
        $body = $body.Substring($heading.Length).Trim()
    }
    if (!$body) { throw '这篇笔记还没有正文。' }
    if ($body -match '\[\[') {
        throw '发现 Obsidian 双链或嵌入。请先改成普通文字或标准 Markdown 链接。'
    }
    if ($body -match '!\[[^\]\n]*\]\([ \t]*<?(?![ \t<]|https?://|data:)[^>)\r\n]+') {
        throw '发现本地图片。请把图片链接改成 https:// 开头的公开地址。'
    }
    $fence = ''
    $description = ''
    foreach ($line in ($body -split '\n')) {
        $text = $line.Trim()
        $marker = [regex]::Match($text, '^(\x60{3,}|~{3,})')
        if ($marker.Success) {
            $sequence = $marker.Groups[1].Value
            if (!$fence) { $fence = $sequence }
            elseif ($sequence.StartsWith($fence) -and $text -eq $sequence) { $fence = '' }
            continue
        }
        if ($fence -or !$text -or $text -match '^(#|>|!|---|\|)') { continue }
        $description = [regex]::Replace($text, '\[([^\]]+)\]\([^)]+\)', '$1')
        $description = ($description -replace '[*_~\x60]', '').Trim()
        if ($description) { break }
    }
    if (!$description) { $description = $title }
    $characters = [Globalization.StringInfo]::new($description)
    if ($characters.LengthInTextElements -gt 65) {
        $description = $characters.SubstringByTextElements(0, 65) + '…'
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $digest = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($file.FullName.ToUpperInvariant())))
    } finally { $sha.Dispose() }
    [pscustomobject] @{
        Title = $title
        Description = $description
        Body = $body
        Slug = 'post-' + $digest.Replace('-', '').Substring(0, 16).ToLowerInvariant()
    }
}

function New-PostContent($Article, [string] $Section, [string] $Published, [string] $Modified = '') {
    $title = ConvertTo-Json -InputObject $Article.Title -Compress
    $description = ConvertTo-Json -InputObject $Article.Description -Compress
    $lines = @('---', "title: $title", "pubDatetime: $Published")
    if ($Modified) { $lines += "modDatetime: $Modified" }
    $lines += @("description: $description", "section: $Section", 'draft: false', '---', '', $Article.Body, '')
    $lines -join "`n"
}

function Invoke-PublishGit([string[]] $GitArgs) {
    $ErrorActionPreference = 'Continue'
    $result = & git @GitArgs 2>&1
    if ($LASTEXITCODE -ne 0) { throw ($result -join [Environment]::NewLine) }
    $result
}

function Publish-Article($Article, [ValidateSet('notes', 'essays')] [string] $Section, [string] $Remote = $githubRemote) {
    if (!(Get-Command git -ErrorAction SilentlyContinue)) {
        throw '找不到 Git。请先安装 Git for Windows，再重新打开发布器。'
    }
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    $checkout = Join-Path $temp ('Gleaning-publish-' + [guid]::NewGuid().ToString('N'))
    try {
        $null = Invoke-PublishGit @('clone', '-q', '--depth', '1', '--single-branch', '--branch', 'main', '--', $Remote, $checkout)
        $relativePath = 'src/content/posts/' + $Article.Slug + '.md'
        $target = Join-Path $checkout $relativePath
        $now = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
        $published = $now
        $modified = ''
        if ([IO.File]::Exists($target)) {
            $old = [IO.File]::ReadAllText($target).Replace("`r`n", "`n")
            $meta = [regex]::Match($old, '\A---\n([\s\S]*?)\n---\n').Groups[1].Value
            $datePattern = '\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z'
            $previous = [regex]::Match($meta, "(?m)^pubDatetime: ($datePattern)$")
            if (!$previous.Success) { throw 'GitHub 上已有同名文件，请检查文件再发布。' }
            $published = $previous.Groups[1].Value
            $oldModified = [regex]::Match($meta, "(?m)^modDatetime: ($datePattern)$").Groups[1].Value
            if ($old -ceq (New-PostContent $Article $Section $published $oldModified)) { return 'unchanged' }
            $modified = $now
        }
        [IO.File]::WriteAllText($target, (New-PostContent $Article $Section $published $modified), $utf8)
        $null = Invoke-PublishGit @('-C', $checkout, 'add', '--', $relativePath)
        $action = if ($modified) { '更新' } else { '发布' }
        $null = Invoke-PublishGit @('-C', $checkout, '-c', 'user.name=Peichen-Shi',
            '-c', 'user.email=176451368+Peichen-Shi@users.noreply.github.com',
            'commit', '-q', '-m', "$action $($Article.Title)")
        $null = Invoke-PublishGit @('-C', $checkout, 'push', 'origin', 'HEAD:refs/heads/main')
        return 'published'
    } finally {
        if (Test-Path -LiteralPath $checkout -PathType Container) {
            $resolved = (Resolve-Path -LiteralPath $checkout).ProviderPath
            $parent = [IO.Path]::GetDirectoryName($resolved)
            if ($parent -ieq $temp.TrimEnd('\', '/') -and (Split-Path -Leaf $resolved) -match '^Gleaning-publish-[a-f0-9]{32}$') {
                Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

if ($LibraryOnly) { return }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
try {
    if (!$FilePath) {
        $picker = [System.Windows.Forms.OpenFileDialog]::new()
        $picker.Title = '选择在 Obsidian 写好的 Markdown'
        $picker.Filter = 'Markdown (*.md)|*.md'
        if ($picker.ShowDialog() -ne 'OK') { return }
        $FilePath = $picker.FileName
        $picker.Dispose()
    }
    $article = Read-Article $FilePath
    $form = [System.Windows.Forms.Form]::new()
    $form.Text = '拾穗 · 发布博文'
    $form.StartPosition = 'CenterScreen'
    $form.AutoScaleMode = 'Dpi'
    $form.Font = [System.Drawing.Font]::new('Microsoft YaHei UI', 10)
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.ClientSize = [System.Drawing.Size]::new(480, 272)

    $layout = [System.Windows.Forms.TableLayoutPanel]::new()
    $layout.Dock = 'Fill'
    $layout.ColumnCount = 1
    $layout.Padding = [System.Windows.Forms.Padding]::new(16)
    $form.Controls.Add($layout)
    $inputs = @()
    foreach ($field in @(@{ Label = '文章标题'; Value = $article.Title }, @{ Label = '简介'; Value = $article.Description })) {
        $label = [System.Windows.Forms.Label]::new()
        $label.AutoSize = $true
        $label.Text = $field.Label
        $layout.Controls.Add($label)
        $input = [System.Windows.Forms.TextBox]::new()
        $input.Dock = 'Top'
        $input.Text = $field.Value
        $layout.Controls.Add($input)
        $inputs += $input
    }
    $sectionLabel = [System.Windows.Forms.Label]::new()
    $sectionLabel.AutoSize = $true
    $sectionLabel.Text = '栏目'
    $layout.Controls.Add($sectionLabel)
    $section = [System.Windows.Forms.ComboBox]::new()
    $section.DropDownStyle = 'DropDownList'
    $section.Dock = 'Top'
    $section.Items.AddRange(@('麦芒', '麦秆'))
    $layout.Controls.Add($section)
    $hint = [System.Windows.Forms.Label]::new()
    $hint.AutoSize = $true
    $hint.Padding = [System.Windows.Forms.Padding]::new(0, 7, 0, 7)
    $hint.Text = '确认后会提交到你的 GitHub 公开仓库。'
    $layout.Controls.Add($hint)
    $submit = [System.Windows.Forms.Button]::new()
    $submit.Text = '发布到拾穗'
    $submit.AutoSize = $true
    $layout.Controls.Add($submit)
    $form.AcceptButton = $submit
    $submit.Add_Click({
        if ($section.SelectedIndex -lt 0 -or !$inputs[0].Text.Trim() -or !$inputs[1].Text.Trim()) {
            [void][System.Windows.Forms.MessageBox]::Show('请选择栏目，并确认标题和简介。', $form.Text)
            return
        }
        $article.Title = $inputs[0].Text.Trim()
        $article.Description = $inputs[1].Text.Trim()
        $sectionId = @('notes', 'essays')[$section.SelectedIndex]
        $submit.Enabled = $false
        $form.UseWaitCursor = $true
        $hint.Text = '正在提交。如弹出 GitHub 登录窗口，请登录。'
        $form.Refresh()
        try {
            $status = Publish-Article $article $sectionId
            $message = if ($status -eq 'unchanged') { '这篇文章与 GitHub 上的版本一致。' }
                else { '已提交到 GitHub。Cloudflare 部署完成后，就可以看到文章。' }
            $open = [System.Windows.Forms.MessageBox]::Show(
                "$message`n`n现在打开文章地址吗？", $form.Text, 'YesNo', 'Information')
            if ($open -eq 'Yes') { Start-Process "$siteUrl/posts/$($article.Slug)/" }
            $form.Close()
        } catch {
            [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, '发布失败', 'OK', 'Error')
            $hint.Text = '请查看错误信息，修正后可以重试。'
        } finally {
            $form.UseWaitCursor = $false
            $submit.Enabled = $true
        }
    })
    [void]$form.ShowDialog()
    $form.Dispose()
} catch {
    [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, '拾穗发布器', 'OK', 'Error')
    exit 1
}
