<#
  在这个目录里跑：
      powershell -ExecutionPolicy Bypass -File .\make-ipa.ps1

  它会：
    1. 检查 / 安装 GitHub CLI（gh）和 git
    2. 让你在浏览器里授权一次
    3. 在你自己的 GitHub 账号下建一个私有仓库，把当前目录推上去
    4. 等 Actions 编译完（约 3-5 分钟）
    5. 把 ipa 下载到当前目录

  编译发生在 GitHub 的 macOS 机器上，这台机器是什么系统都行。

  注意：gh / git / winget 往 stderr 写东西是它们的正常行为，不代表失败。
  所以这里不用 $ErrorActionPreference = 'Stop'，一律改成看 $LASTEXITCODE。
#>

$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath $PSScriptRoot

function Say($m) { Write-Host $m -ForegroundColor Cyan }
function Ok($m)  { Write-Host $m -ForegroundColor Green }
function Bad($m) { Write-Host $m -ForegroundColor Red }

Say "=== TeslaDrug -> ipa ==="

# ---------- 0. 检查目录 ----------
if (-not (Test-Path ".github\workflows\build-ipa.yml")) {
    Bad "当前目录里没有 .github\workflows\build-ipa.yml"
    Bad "把 TeslaDrug-repo.zip 解压后，进到解压出来的那个文件夹里再运行。"
    Read-Host "回车退出"
    exit 1
}

# ---------- 1. 依赖 ----------
function Ensure-Tool($name, $wingetId) {
    if (Get-Command $name -ErrorAction SilentlyContinue) {
        Ok "  $name 已安装"
        return $true
    }
    Say "  正在安装 $name ..."
    winget install --id $wingetId --silent --accept-package-agreements --accept-source-agreements *> $null
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                [System.Environment]::GetEnvironmentVariable("Path", "User")
    if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
        Bad "  $name 装好了但当前窗口还看不到。"
        Bad "  关掉这个窗口，重新运行一次这个脚本。"
        Read-Host "回车退出"
        return $false
    }
    Ok "  $name 装好了"
    return $true
}

Say "检查依赖..."
if (-not (Ensure-Tool "git" "Git.Git")) { exit 1 }
if (-not (Ensure-Tool "gh"  "GitHub.cli")) { exit 1 }

# ---------- 2. 授权 ----------
Say "检查 GitHub 授权..."
gh auth status --hostname github.com *> $null

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Say "需要授权一次。"
    Say "浏览器会自动打开。先复制窗口里出现的那串 XXXX-XXXX，"
    Say "粘到浏览器里，点 Continue，再点 Authorize github。"
    Write-Host ""
    gh auth login --hostname github.com --git-protocol https --web
    if ($LASTEXITCODE -ne 0) {
        Bad "授权没成功。"
        Read-Host "回车退出"
        exit 1
    }
}

$login = (gh api user --jq .login 2>$null)
if (-not $login) {
    Bad "拿不到 GitHub 用户名，授权可能没完成。重新运行一次这个脚本。"
    Read-Host "回车退出"
    exit 1
}
Ok "  已登录：$login"

# ---------- 3. 建仓库并推上去 ----------
$repoName = "tesladrug-ipa"
Say "准备仓库 $login/$repoName ..."

if (-not (Test-Path ".git")) {
    git init -b main *> $null
}
git config user.name  $login *> $null
git config user.email "$login@users.noreply.github.com" *> $null

git add -A *> $null
git commit -m "build ipa" --allow-empty *> $null

gh repo view "$login/$repoName" *> $null
$exists = ($LASTEXITCODE -eq 0)

if ($exists) {
    Say "  仓库已存在，推送新提交"
    git remote remove origin *> $null
    git remote add origin "https://github.com/$login/$repoName.git"
    git push -u origin main --force *> $null
    if ($LASTEXITCODE -ne 0) {
        Bad "推送失败。检查网络。"
        Read-Host "回车退出"
        exit 1
    }
} else {
    Say "  新建私有仓库并推送"
    gh repo create $repoName --private --source=. --remote=origin --push *> $null
    if ($LASTEXITCODE -ne 0) {
        Bad "建仓库失败。到 https://github.com/$login 看看有没有 tesladrug-ipa。"
        Read-Host "回车退出"
        exit 1
    }
}
Ok "  代码已推送"

# ---------- 4. 等 Actions ----------
Say "等待 Actions 开始..."
$runId = $null
for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Seconds 5
    $json = gh run list --repo "$login/$repoName" --limit 1 --json databaseId,status,conclusion 2>$null
    if ($json) {
        try {
            $run = ($json | ConvertFrom-Json) | Select-Object -First 1
            if ($run -and $run.databaseId) { $runId = $run.databaseId; break }
        } catch {}
    }
}

if (-not $runId) {
    Bad "没等到构建记录。"
    Bad "去 https://github.com/$login/$repoName/actions 看有没有 build-ipa，"
    Bad "有的话手动点 Run workflow。"
    Read-Host "回车退出"
    exit 1
}

Say "构建中（约 3-5 分钟），进度会显示在窗口里..."
gh run watch $runId --repo "$login/$repoName" --exit-status
$conclusion = (gh run view $runId --repo "$login/$repoName" --json conclusion --jq .conclusion 2>$null)

if ($conclusion -ne "success") {
    Bad ""
    Bad "构建没成功（$conclusion）。下面是失败日志的最后 40 行："
    Write-Host ""
    gh run view $runId --repo "$login/$repoName" --log-failed 2>$null | Select-Object -Last 40
    Write-Host ""
    Bad "把上面 error: 那几行发出来。"
    Read-Host "回车退出"
    exit 1
}
Ok "构建成功"

# ---------- 5. 下载 ipa ----------
Say "下载 ipa..."
$dest = Join-Path $PSScriptRoot "ipa"
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
New-Item -ItemType Directory -Path $dest | Out-Null
gh run download $runId --repo "$login/$repoName" --name TeslaDrug-ipa --dir $dest
Ok "  已下载到 $dest"

# ---------- 6. 整理 ----------
$ipa = Get-ChildItem -Path $dest -Filter *.ipa -Recurse | Select-Object -First 1
if ($ipa) {
    $final = Join-Path $PSScriptRoot "TeslaDrug-unsigned.ipa"
    Copy-Item $ipa.FullName $final -Force
    $mb = [math]::Round((Get-Item $final).Length / 1048576, 2)
    Ok ""
    Ok "================================================"
    Ok " 好了：$final  ($mb MB)"
    Ok "================================================"
    Ok " 用 TrollStore 打开这个文件即可安装。"
    Ok ""
} else {
    Bad "artifact 里没找到 .ipa，去 Actions 页面手动下载。"
}

Write-Host ""
Read-Host "回车关闭"
