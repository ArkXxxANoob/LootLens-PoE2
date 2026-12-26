$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, System.Web.Extensions, System.IO.Compression
try {
  Add-Type -Path (Join-Path $PSScriptRoot 'Engine.cs'), (Join-Path $PSScriptRoot 'App.cs') -ReferencedAssemblies System, System.Core, System.Windows.Forms, System.Drawing, System.Web.Extensions, System.IO.Compression -IgnoreWarnings
  [BuildTracker.App]::Run((Split-Path $PSScriptRoot -Parent))
} catch {
  $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
  [System.Windows.Forms.MessageBox]::Show("The tracker could not start:`n`n$($e.Message)") | Out-Null
}
