# Rust toolchain environment (Windows, explicit homes).
# Usage:  . .\env-rust.ps1   (dot-source to affect current shell)
$env:RUSTUP_HOME = 'D:\DevProgramsSDK\.rustup'
$env:CARGO_HOME  = 'D:\DevProgramsSDK\.cargo'
$env:PATH = "$env:CARGO_HOME\bin;$env:PATH"

Write-Output "RUSTUP_HOME=$env:RUSTUP_HOME"
Write-Output "CARGO_HOME=$env:CARGO_HOME"
& rustc -V
& cargo -V
