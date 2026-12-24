Option Explicit
Dim shell, fso, folder, launcher
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
folder = fso.GetParentFolderName(WScript.ScriptFullName)
launcher = fso.BuildPath(folder, "Run-TopSolid-Tools-Manager.cmd")
' Legacy entry point now displays diagnostics instead of hiding startup failures.
shell.Run """" & launcher & """", 1, False
