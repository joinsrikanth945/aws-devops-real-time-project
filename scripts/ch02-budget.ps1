# Chapter 2: monthly cost budget with email alerts (50% and 80% actual, 100% forecast), created with the AWS CLI.
# (CloudFormation's AWS::Budgets::Budget type isn't offered in every Region, e.g. eu-north-1, so it lives here.)
#   .\scripts\ch02-budget.ps1 -Email you@example.com [-Budget 30]
# Safe to run again: an existing budget is left as it is.
param(
    [Parameter(Mandatory = $true)][string]$Email,
    [int]$Budget = 30,
    [string]$Project = "awsdp"
)
$name = "$Project-monthly"
$account = aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -ne 0) { throw "Not signed in. Run: aws login --profile awsdp" }

$existing = aws budgets describe-budgets --account-id $account --query "Budgets[?BudgetName=='$name'].BudgetName" --output text 2>$null
if ($existing -eq $name) {
    Write-Host "Budget $name already exists."
} else {
    $budgetJson = '{"BudgetName":"' + $name + '","BudgetLimit":{"Amount":"' + $Budget + '","Unit":"USD"},"TimeUnit":"MONTHLY","BudgetType":"COST"}'
    $sub = '"Subscribers":[{"SubscriptionType":"EMAIL","Address":"' + $Email + '"}]'
    $n50  = '{"Notification":{"NotificationType":"ACTUAL","ComparisonOperator":"GREATER_THAN","Threshold":50,"ThresholdType":"PERCENTAGE"},' + $sub + '}'
    $n80  = '{"Notification":{"NotificationType":"ACTUAL","ComparisonOperator":"GREATER_THAN","Threshold":80,"ThresholdType":"PERCENTAGE"},' + $sub + '}'
    $n100 = '{"Notification":{"NotificationType":"FORECASTED","ComparisonOperator":"GREATER_THAN","Threshold":100,"ThresholdType":"PERCENTAGE"},' + $sub + '}'
    $notes = '[' + $n50 + ',' + $n80 + ',' + $n100 + ']'
    $b = Join-Path $env:TEMP "awsdp-budget.json"
    $n = Join-Path $env:TEMP "awsdp-budget-notifications.json"
    $utf8 = New-Object System.Text.UTF8Encoding($false)       # no BOM: the AWS CLI can't read JSON files with one
    [System.IO.File]::WriteAllText($b, $budgetJson, $utf8)
    [System.IO.File]::WriteAllText($n, $notes, $utf8)
    aws budgets create-budget --account-id $account --budget "file://$b" --notifications-with-subscribers "file://$n"
    if ($LASTEXITCODE -ne 0) { throw "Budget could not be created (see the error above)." }
    Remove-Item $b, $n -ErrorAction SilentlyContinue
    Write-Host "Budget $name created: $Budget USD a month, emails at 50% and 80% actual and 100% forecast."
}
aws budgets describe-budgets --account-id $account --query "Budgets[?BudgetName=='$name'].[BudgetName,BudgetLimit.Amount,BudgetLimit.Unit,TimeUnit]" --output table
