Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function New-DevKitExitException {
    <#
    .SYNOPSIS
    Builds an exception that carries an explicit CLI exit code.
    .DESCRIPTION
    Most failures exit 1. A safety or policy refusal exits 4 and an approval
    requirement exits 3. The exit code travels in Exception.Data so the
    top-level script can map it without matching message text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [Parameter(Mandatory = $true)][int]$ExitCode
    )

    $Exception = New-Object System.Exception($Message)
    $Exception.Data['DevKitExitCode'] = $ExitCode
    return $Exception
}

function Get-DevKitErrorExitCode {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $Exception = $ErrorRecord.Exception
    while ($null -ne $Exception) {
        if ($null -ne $Exception.Data -and $Exception.Data.Contains('DevKitExitCode')) {
            return [int]$Exception.Data['DevKitExitCode']
        }
        $Exception = $Exception.InnerException
    }
    return 1
}
