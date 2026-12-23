Dim shell, fso, scriptDir, psScript, argsStr, i, cmd
Set fso = CreateObject("Scripting.FileSystemObject")
scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
psScript = scriptDir & "\app\ChargerOverlayApp.ps1"

If Not fso.FileExists(psScript) Then
    MsgBox "Could not find app\ChargerOverlayApp.ps1." & vbCrLf & "Make sure you extracted the entire ZIP folder before launching.", 16, "BeyondZenith Charger Overlay"
    WScript.Quit 1
End If

argsStr = ""
For i = 0 To WScript.Arguments.Count - 1
    argsStr = argsStr & " " & WScript.Arguments(i)
Next

cmd = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File """ & psScript & """" & argsStr
Set shell = CreateObject("WScript.Shell")
shell.Run cmd, 0, False
