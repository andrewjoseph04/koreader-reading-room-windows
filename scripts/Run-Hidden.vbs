Option Explicit

Dim shell
Dim fileSystem
Dim scriptPath
Dim command
Dim exitCode

If WScript.Arguments.Count <> 1 Then
    WScript.Quit 2
End If

scriptPath = WScript.Arguments(0)
Set fileSystem = CreateObject("Scripting.FileSystemObject")
If Not fileSystem.FileExists(scriptPath) Then
    WScript.Quit 2
End If

Set shell = CreateObject("WScript.Shell")
command = "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & scriptPath & """"
exitCode = shell.Run(command, 0, True)
WScript.Quit exitCode
