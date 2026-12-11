# DevKit test suite: Schema

    Write-Host 'Test: schema matrix' -ForegroundColor Cyan
    $Matrix = Join-Path $TestRoot 'schema-project'
    $MatrixInit = Invoke-DevKit -Arguments @('init', '-Path', $Matrix, '-ProjectId', 'schema-project')
    Write-Check -Condition ($MatrixInit.ExitCode -eq 0) -Message 'schema fixture initializes'
    $MatrixConfigPath = Join-Path $Matrix '.devkit/config.json'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.schemaVersion = 1
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $SchemaOne = Invoke-DevKit -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($SchemaOne.ExitCode -eq 2) -Message 'schema 1 config is refused with exit code 2'
    Write-Check -Condition ($SchemaOne.Output -match 'Unsupported config schema 1') -Message 'schema 1 refusal is explicit'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.schemaVersion = 3
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $SchemaThree = Invoke-DevKit -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($SchemaThree.ExitCode -eq 2) -Message 'newer config schema is refused with exit code 2'
    Write-Check -Condition ($SchemaThree.Output -match 'roms install devkit:=') -Message 'newer schema names the install command'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.schemaVersion = 2
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $MatrixSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Matrix)
    Write-Check -Condition ($MatrixSetup.ExitCode -eq 0) -Message 'schema fixture setup succeeds'
    $MatrixConfig = [System.IO.File]::ReadAllText($MatrixConfigPath) | ConvertFrom-Json
    $MatrixConfig.engine.version = '99.0.0'
    Write-DevKitConfig -Config $MatrixConfig -Path $MatrixConfigPath
    $VersionSetup = Invoke-DevKit -Arguments @('setup', '-Path', $Matrix)
    Write-Check -Condition ($VersionSetup.ExitCode -eq 0) -Message 'version mismatch does not block setup'
    $VersionMismatch = Invoke-DevKit -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($VersionMismatch.ExitCode -eq 0) -Message 'version mismatch alone does not block validation'
    Write-Check -Condition ($VersionMismatch.Output -match 'Version mismatch alone does not block') -Message 'version mismatch is reported as a warning'
    $RuntimeSchema2 = New-TestRuntimeFixture -Root (Join-Path $TestRoot 'runtime-schema2') -Schema 2 -SourceRoot $script:RuntimeRoot
    $RuntimeSchema2Result = Invoke-DevKitScript -ScriptPath (Join-Path $RuntimeSchema2 'devkit.ps1') -Arguments @('validate', '-Path', $Matrix)
    Write-Check -Condition ($RuntimeSchema2Result.ExitCode -eq 2) -Message 'newer runtime schema is refused with exit code 2'
    Write-Check -Condition ($RuntimeSchema2Result.Output -match 'unsupported schema') -Message 'newer runtime schema refusal is explicit'

    Write-Host ''
    Write-Host 'Test: payload enumerator' -ForegroundColor Cyan
    $PayloadSource = Join-Path $TestRoot 'payload-source'
    Copy-DevKitPayload -SourceRoot $DevKitRoot -DestinationRoot $PayloadSource
    $PayloadFiles = @(Get-DevKitPayloadFiles -SourceRoot $PayloadSource)
    Write-Check -Condition ($PayloadFiles.Count -gt 0) -Message 'payload enumerator returns files'
    Write-Check -Condition ($PayloadFiles -contains 'devkit.ps1') -Message 'payload includes devkit.ps1'
    Write-Check -Condition ($PayloadFiles -contains 'devkit.cmd') -Message 'payload includes devkit.cmd'
    Write-Check -Condition ($PayloadFiles -contains 'src/Lib/Payload.ps1') -Message 'payload includes the enumerator'
    Write-Check -Condition ($PayloadFiles -contains 'templates/project/.devkit/profile/AGENTS.md') -Message 'payload includes the project profile template'
    Write-Check -Condition (-not ($PayloadFiles -contains 'runtime.json')) -Message 'payload excludes runtime.json'
    Write-Check -Condition (-not ($PayloadFiles -contains 'roms_package.json')) -Message 'payload excludes roms_package.json'
    Write-Check -Condition (-not ($PayloadFiles -match '(?i)^(tests|docs|plan|examples)/')) -Message 'payload excludes core-only trees'
    Write-Check -Condition (-not ($PayloadFiles -match '(?i)^src/Core/')) -Message 'payload excludes core tooling'
    $TestPaths = @($PayloadFiles | Where-Object { [string]$_ -match '(?i)test' })
    Write-Check -Condition ($TestPaths.Count -eq 0) -Message 'payload contains no test paths'
    $SortedPayload = @($PayloadFiles | Sort-Object)
    Write-Check -Condition (($SortedPayload -join "`n") -eq ($PayloadFiles -join "`n")) -Message 'payload is sorted'
    Write-Check -Condition ((@($PayloadFiles | Select-Object -Unique)).Count -eq $PayloadFiles.Count) -Message 'payload entries are unique'
    foreach ($Case in @(
            @{ Path = 'src/Lib/test-helper.ps1'; Label = 'test path' },
            @{ Path = 'src/Lib/.git/config'; Label = 'Git path' },
            @{ Path = 'src/Lib/builder.ps1'; Label = 'builder path' },
            @{ Path = '../escape.ps1'; Label = 'parent traversal' },
            @{ Path = '/absolute.ps1'; Label = 'absolute path' },
            @{ Path = 'src//Lib/file.ps1'; Label = 'unnormalized path' },
            @{ Path = 'C:/drive.ps1'; Label = 'drive path' }
        )) {
        $Rejected = $false
        try {
            $null = Test-DevKitPayloadRelativePath -RelativePath $Case.Path
        }
        catch {
            $Rejected = $true
        }
        Write-Check -Condition $Rejected -Message ("payload rejects the {0}" -f $Case.Label)
    }
    $HiddenPayload = Join-Path $PayloadSource 'src/Lib/payload-hidden.ps1'
    [System.IO.File]::WriteAllText($HiddenPayload, "# hidden`n")
    (Get-Item -LiteralPath $HiddenPayload -Force).Attributes = [System.IO.FileAttributes]::Hidden
    $HiddenRejected = $false
    try {
        $null = Get-DevKitPayloadFiles -SourceRoot $PayloadSource
    }
    catch {
        $HiddenRejected = $true
    }
    finally {
        (Get-Item -LiteralPath $HiddenPayload -Force).Attributes = [System.IO.FileAttributes]::Normal
        Remove-Item -LiteralPath $HiddenPayload -Force
    }
    Write-Check -Condition $HiddenRejected -Message 'payload rejects hidden files'
    $PayloadCommand = Join-Path $PayloadSource 'devkit.cmd'
    $DisabledPayloadCommand = Join-Path $PayloadSource 'devkit.cmd.disabled'
    Move-Item -LiteralPath $PayloadCommand -Destination $DisabledPayloadCommand
    $MissingRejected = $false
    try {
        $null = Get-DevKitPayloadFiles -SourceRoot $PayloadSource
    }
    catch {
        $MissingRejected = $true
    }
    finally {
        Move-Item -LiteralPath $DisabledPayloadCommand -Destination $PayloadCommand
    }
    Write-Check -Condition $MissingRejected -Message 'payload requires the entry wrapper'

    Write-Host ''
    Write-Host 'Test: validation command rename' -ForegroundColor Cyan
    Assert-Path -Path (Join-Path $DevKitRoot 'src/Commands/Invoke-DevKitValidation.ps1') -Label 'renamed validation command'
    Assert-NoPath -Path (Join-Path $DevKitRoot 'src/Commands/Test-DevKitProject.ps1') -Label 'old validation command'
    $ValidationText = [System.IO.File]::ReadAllText((Join-Path $DevKitRoot 'src/Commands/Invoke-DevKitValidation.ps1'))
    Write-Check -Condition ($ValidationText -match 'function Invoke-DevKitValidation') -Message 'validation function uses the new name'
    Write-Check -Condition ($ValidationText -notmatch 'function Test-DevKitProject') -Message 'old validation function is gone'

    Write-Host ''
