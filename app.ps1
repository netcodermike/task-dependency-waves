param([Parameter(Mandatory=$true, Position=0)][string] $InputPath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
function Invoke-Analysis($data) {
    $tasks = $data['tasks']
    if ($tasks -isnot [System.Collections.IDictionary] -or $tasks.psbase.Count -eq 0) {
        throw 'Enter a nonempty task map'
    }
    $taskNames = $tasks.psbase.Keys
    $counts = [System.Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
    $dependents = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($task in $taskNames) {
        if ([string]::IsNullOrWhiteSpace($task) -or $tasks[$task] -isnot [array]) {
            throw 'Every task needs a nonblank name and an array of prerequisites'
        }
        $counts.Add($task, 0)
        $dependents.Add($task, [System.Collections.Generic.List[string]]::new())
    }
    foreach ($task in $taskNames) {
        $prerequisites = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($dependency in $tasks[$task]) {
            if ($dependency -isnot [string] -or !$counts.ContainsKey($dependency)) {
                throw "Task '$task' has a missing or invalid prerequisite"
            }
            if ($prerequisites.Add($dependency)) { $dependents[$dependency].Add($task) }
        }
        $counts[$task] = $prerequisites.Count
    }
    $ready = [System.Collections.Generic.List[string]]::new()
    foreach ($task in $taskNames) {
        if ($counts[$task] -eq 0) { $ready.Add($task) }
    }
    $waves = [System.Collections.Generic.List[object]]::new()
    $executionOrder = [System.Collections.Generic.List[object]]::new()
    $peak = 0
    while ($ready.Count) {
        $wave = @($ready | Sort-Object -CaseSensitive)
        $waves.Add($wave)
        $peak = [Math]::Max($peak, $wave.Count)
        $ready.Clear()
        foreach ($task in $wave) {
            $executionOrder.Add([ordered]@{ task = $task; wave = $waves.Count })
            foreach ($dependent in $dependents[$task]) {
                $counts[$dependent]--
                if ($counts[$dependent] -eq 0) { $ready.Add($dependent) }
            }
        }
    }
    if ($executionOrder.Count -ne $taskNames.Count) {
        $blocked = @($taskNames | Where-Object { $counts[$_] -gt 0 } | Sort-Object -CaseSensitive)
        throw "Dependencies contain a cycle. Blocked tasks: $($blocked -join ', ')"
    }
    [ordered]@{ waves = $waves.ToArray(); executionOrder = $executionOrder.ToArray(); peakConcurrency = $peak }
}

try {
    $jsonOptions = @{ AsHashtable = $true; NoEnumerate = $true }
    if ($PSVersionTable.PSVersion -ge [version]'7.5') { $jsonOptions.DateKind = 'String' }
    $payload = Get-Content -LiteralPath $InputPath -Raw | ConvertFrom-Json @jsonOptions
    if ($payload -isnot [System.Collections.IDictionary]) { throw 'Input must be a JSON object' }
    Invoke-Analysis $payload | ConvertTo-Json -Depth 30 -Compress
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 2
}
