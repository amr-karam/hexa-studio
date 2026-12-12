<#
.SYNOPSIS
  One-time agent sign-in setup for HEXA Studio.
.DESCRIPTION
  Lets the agent sign in to Cloudflare (Wrangler) and activate the two
  pending integrations, with only the approvals a human must click:

    1. Cloudflare: clears a malformed CLOUDFLARE_API_TOKEN if present, then
       either `wrangler login` (browser OAuth, recommended) or a pasted API
       token. Afterwards the agent deploys via the stored OAuth session in
       %APPDATA%\xdg.config\.wrangler - no password ever touches this repo.
    2. GoatCounter: opens signup. You create the counter (email verification
       goes to your inbox - that step cannot be automated), then this script
       swaps your counter code into index.html + project.html and removes
       the activation TODO comments.
    3. Decap OAuth proxy: deploys oauth-proxy/ as a Cloudflare Worker, guides
       GitHub OAuth App creation, sets Worker secrets via wrangler's own
       interactive prompt, and writes base_url into admin/config.yml.

  Secrets are NEVER written to the repo and never passed as CLI arguments.
  Re-runnable: each step detects existing state and skips gracefully.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\setup-auth.ps1
#>
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Say  { param([string]$m) Write-Host $m }
function Ask  { param([string]$m) Read-Host $m }
function AskY { param([string]$m, [bool]$def = $true)
  $a = Read-Host "$m [$('Y','n'[[int]!$def])]"
  if ([string]::IsNullOrWhiteSpace($a)) { return $def }
  return $a -match '^(y|yes)$'
}
function Invoke-Wrangler {
  if (Get-Command wrangler -ErrorAction SilentlyContinue) { wrangler @args }
  else { npx --yes wrangler @args }
}
function Read-Utf8  { param([string]$p) [IO.File]::ReadAllText($p) }
function Write-Utf8 { param([string]$p, [string]$c)
  $enc = New-Object System.Text.UTF8Encoding($false)
  [IO.File]::WriteAllText($p, $c, $enc)
}

# ---------------------------------------------------------------- Cloudflare
Say ''
Say '== 1/3 Cloudflare sign-in (Wrangler) =='
$tok = [Environment]::GetEnvironmentVariable('CLOUDFLARE_API_TOKEN', 'User')
if ($tok -and $tok.Length -lt 30) {
  Say ("Found a malformed CLOUDFLARE_API_TOKEN (User scope, {0} chars; real tokens are ~40)." -f $tok.Length)
  Say 'It shadows wrangler login and the API rejects it (error 6111).'
  if (AskY 'Clear it and use wrangler login instead') {
    [Environment]::SetEnvironmentVariable('CLOUDFLARE_API_TOKEN', $null, 'User')
    Remove-Item Env:CLOUDFLARE_API_TOKEN -ErrorAction SilentlyContinue
    Say 'Cleared. (New terminals pick this up automatically.)'
  } else {
    Say 'Leaving the bad token in place - wrangler login/deploy will keep failing until it is fixed.'
  }
}
$choice = Ask 'Sign in via [L] wrangler login (browser, recommended) or [T] paste API token (x to skip)'
$cfOk = $false
if ($choice -match '^[Ll]') {
  Remove-Item Env:CLOUDFLARE_API_TOKEN -ErrorAction SilentlyContinue
  Say 'Opening browser OAuth - approve the Cloudflare login, then return here.'
  Invoke-Wrangler login
}
elseif ($choice -match '^[Tt]') {
  $sec = Read-Host 'Paste Cloudflare API token (input hidden)' -AsSecureString
  $plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
  if ($plain.Length -lt 30) {
    Say "That token looks too short ({0} chars) - real Cloudflare tokens are ~40. Not saved." -f $plain.Length
  } else {
    [Environment]::SetEnvironmentVariable('CLOUDFLARE_API_TOKEN', $plain, 'User')
    $env:CLOUDFLARE_API_TOKEN = $plain
    Say 'Token saved to your User environment (never written to the repo).'
  }
  $plain = $null
}
$out = Invoke-Wrangler whoami 2>&1 | Out-String
$cfOk = ($LASTEXITCODE -eq 0)
if ($cfOk) { Say 'Cloudflare sign-in OK - the agent can now use wrangler autonomously.' }
else { Say 'Cloudflare sign-in NOT confirmed - worker deploy step will be skipped. Re-run after fixing.' }

# --------------------------------------------------------------- GoatCounter
Say ''
Say '== 2/3 GoatCounter activation =='
Say 'Signup needs your email inbox for verification, so this part is yours to click:'
Say '  1. Create a free counter at https://goatcounter.com (site code e.g. hexa-studio)'
Say '  2. Verify the email, then enter the code below - this script updates both HTML files.'
Start-Process 'https://goatcounter.com/'
$code = Ask 'GoatCounter site code once created (blank to skip)'
if ($code -match '^[A-Za-z0-9-]+$') {
  foreach ($f in 'index.html', 'project.html') {
    $c = Read-Utf8 $f
    $c = $c -replace '(?s)<!-- Behavior analytics.*?-->', "<!-- Behavior analytics - privacy-friendly, no cookies, aggregates only. Counter: $code.goatcounter.com -->"
    $c = $c -replace 'hexa-studio\.goatcounter\.com', "$code.goatcounter.com"
    Write-Utf8 $f $c
    Say "Updated $f -> https://$code.goatcounter.com/count"
  }
  Say "Confirm the dashboard loads: https://$code.goatcounter.com"
} else {
  Say 'Skipped. Re-run this script (or edit both HTML files) once the counter exists.'
}

# ------------------------------------------------------------ Decap OAuth proxy
Say ''
Say '== 3/3 Decap OAuth proxy (Cloudflare Worker) =='
if (-not $cfOk) {
  Say 'Skipped: Cloudflare is not signed in yet. Re-run after step 1 succeeds.'
} else {
  Push-Location 'oauth-proxy'
  $deployOut = Invoke-Wrangler deploy 2>&1 | Out-String
  Write-Host $deployOut
  $workerUrl = $null
  if ($deployOut -match 'https://[A-Za-z0-9.-]+\.workers\.dev') { $workerUrl = $Matches[0].TrimEnd('/') }
  if (-not $workerUrl) {
    Say 'Deploy output did not include a workers.dev URL - copy it from the Cloudflare dashboard and set base_url in admin/config.yml manually.'
  } else {
    Say "Worker URL: $workerUrl"
    Say 'Now create the GitHub OAuth App (one-time, your GitHub login):'
    Say "  Name:              HEXA Studio Decap CMS"
    Say "  Homepage URL:      https://amr-karam.github.io/hexa-studio/"
    Say "  Callback URL:      $workerUrl/callback?provider=github"
    Start-Process 'https://github.com/settings/developers'
    $done = Ask 'Created the OAuth App? Press Enter to continue, or type skip'
    if ($done -notmatch 'skip') {
      Say 'Wrangler will prompt for each value securely - nothing is echoed or saved to disk:'
      Invoke-Wrangler secret put GITHUB_OAUTH_ID
      Invoke-Wrangler secret put GITHUB_OAUTH_SECRET
      Pop-Location
      $cfgPath = Join-Path $root 'admin/config.yml'
      $cfg = Read-Utf8 $cfgPath
      $new = $cfg -replace '(?m)^\s*# OAuth proxy.*\r?\n\s*# uncomment and set base_url.*\r?\n\s*# base_url:.*\r?\n', "  base_url: $workerUrl`r`n"
      if ($new -eq $cfg) {
        $new = $cfg -replace '# base_url: https://hexa-studio-decap-oauth\.<subdomain>\.workers\.dev', "base_url: $workerUrl"
      }
      if ($new -ne $cfg) { Write-Utf8 $cfgPath $new; Say "admin/config.yml base_url -> $workerUrl" }
      else { Say 'Could not auto-edit admin/config.yml - set base_url manually (see oauth-proxy/README.md).' }
      Push-Location $root
    } else {
      Pop-Location
      Say 'Skipped secrets + config. Finish later per oauth-proxy/README.md steps 1-3.'
      Push-Location $root
    }
  }
  Pop-Location -ErrorAction SilentlyContinue
}

# ------------------------------------------------------------------- finish
Say ''
Say 'Done. Verify:  npx wrangler whoami  |  open https://amr-karam.github.io/hexa-studio/admin/'
if (AskY 'Commit + push the activation changes (HTML/config only, no secrets)' $false) {
  git add index.html project.html admin/config.yml
  git commit -m 'feat(auth): activate GoatCounter + Decap OAuth proxy login'
  git push
  Say 'Pushed. GitHub Pages rebuilds /admin/ with the new config.'
}
Say 'Full model + troubleshooting: docs/agent-auth.md'
