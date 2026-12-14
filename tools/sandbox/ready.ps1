if ([Environment]::UserName -ne 'WDAGUtilityAccount' -or $PSScriptRoot -ine 'C:\JDInput') {throw 'Windows Sandbox only'}
[Environment]::UserName | Set-Content -LiteralPath C:\JDResults\ready.txt
