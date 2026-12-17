# Load environment file with += (append) and <= (prepend) support
# Format: KEY=VALUE | KEY+=value (append) | KEY<=value (prepend)
# Separator for path-like variables uses (char env_sep), platform-appropriate.
#
# Note on PATH handling:
# Nu on Windows loads $env.PATH as list<string>, on Linux as : -separated string.
# The += handler branches on type (list->append, string->concat with env_sep).
# A safety net at the bottom ensures system PATH entries survive even if
# the intermediate processing loses them (observed on Windows with Nu 0.113+).
def --env load-env-file [path: string] {
    if not ($path | path exists) { return }
    let lines = (open $path
        | lines
        | where {|line|
            let t = ($line | str trim)
            ($t | is-not-empty) and not ($t | str starts-with "#")
        })

    for line in $lines {
        let eq = ($line | str index-of "=")
        if $eq < 0 { continue }
        let raw_key = ($line | str substring 0..<$eq | str trim)
        let raw_val = ($line | str substring ($eq + 1).. | str trim)
        let value = if ($raw_val | str starts-with "~") { $raw_val | path expand } else { $raw_val }

        if ($raw_key | str ends-with "+") {
            let key = ($raw_key | str substring 0..<-1)
            let cur = ($env | get -o $key)
            let new = if ($cur | describe | str starts-with "list") {
                $cur | append $value
            } else if ($cur | is-empty) {
                $value
            } else {
                $"($cur)(char env_sep)($value)"
            }
            load-env ({} | insert $key $new)
        } else if ($raw_key | str ends-with "<") {
            let key = ($raw_key | str substring 0..<-1)
            let cur = ($env | get -o $key)
            let new = if ($cur | describe | str starts-with "list") {
                $cur | prepend $value
            } else if ($cur | is-empty) {
                $value
            } else {
                $"($value)(char env_sep)($cur)"
            }
            load-env ({} | insert $key $new)
        } else {
            load-env ({} | insert $raw_key $value)
        }
    }
}

# Save original system PATH before load-env-file modifies it.
# This safety net ensures system entries survive even if intermediate
# processing (load-env on +=) accidentally replaces PATH (observed on Windows).
let _system_path = ($env.PATH | default ($env.Path | default ""))

# Home portability: directly launched Windows nushell has no HOME; HOME injected by git-bash is a POSIX-style path (/c/...), which path join cannot parse.
# On Windows, always use nushell's built-in home; on Unix, respect the HOME override.
let home = (if ($nu.os-info.name == "windows") { $nu.home-dir } else { ($env.HOME? | default $nu.home-dir) })

load-env-file ($home | path join ".env_common")
load-env-file ($home | path join ".env_self")

# Convert PATH to list
$env.PATH = ($env.PATH | split row (char env_sep))

# Safety net: merge back any original system PATH entries that got lost
# during load-env-file processing (see _system_path above for context).
let _sys = ($_system_path | split row (char env_sep) | where {|p| ($p | str trim) != "" })
let _sys_missing = ($_sys | where {|p| $p not-in ($env.PATH | default []) })
if ($_sys_missing | length) > 0 {
    $env.PATH = ($env.PATH | append $_sys_missing)
}

# pnpm
# On Windows, PNPM_HOME comes from the scoop pnpm package (machine environment);
# overriding it here with a POSIX-only path breaks global installs.
if ($nu.os-info.name != "windows") {
    $env.PNPM_HOME = $"($home)/.local/share/pnpm"
    $env.PATH = ($env.PATH | prepend $env.PNPM_HOME)
}

# GitHub token
# gh auth token 在 Windows 上单次约 400ms（进程启动税 + Defender 扫描），是 REPL
# 启动慢的主因，跑 24h TTL 缓存；过期或 gh 失败时回退旧缓存，不阻塞启动。
let token_cache = [$nu.cache-dir github-token] | path join
mut gh_token = (if ($token_cache | path exists) { open --raw $token_cache | str trim } else { "" })
let token_stale = (if ($token_cache | path exists) {
    ((date now) - (ls $token_cache | get 0.modified)) >= 1day
} else {
    true
})
if $token_stale {
    mkdir ($token_cache | path dirname)
    try {
        let fresh = (gh auth token | str trim)
        if not ($fresh | is-empty) {
            $gh_token = $fresh
            $fresh | save -f $token_cache
        }
    }
}
if not ($gh_token | is-empty) {
    $env.GITHUB_TOKEN = $gh_token
}

# Editor
if (which nixvim | is-not-empty) {
    $env.EDITOR = "nixvim"
}

# Alias vi/vim → nvim
alias vi = nvim
alias vim = nvim

