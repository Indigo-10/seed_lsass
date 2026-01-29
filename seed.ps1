#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Creates a local user and scheduled task for lab environment
.DESCRIPTION
    This script creates a local user 'lab_admin' and sets up a scheduled task
    that simulates a user session by keeping credentials in LSASS.
    Designed to be run standalone and is idempotent.
#>

[CmdletBinding()]
param()

# Configuration
$Username = "lab_admin"
$Password = "password123"
$TaskName = "LabAdminBackgroundTask"
$Description = "Simulates user session for lab - keeps lab_admin creds in LSASS"

# Function to create local user
function Create-LocalUser {
    param(
        [string]$UserName,
        [string]$UserPassword
    )
    
    try {
        # Check if user already exists
        $existingUser = Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue
        
        if ($existingUser) {
            Write-Host "User '$UserName' already exists. Updating password..." -ForegroundColor Yellow
            $SecurePassword = ConvertTo-SecureString $UserPassword -AsPlainText -Force
            Set-LocalUser -Name $UserName -Password $SecurePassword
            Write-Host "Password updated for user '$UserName'" -ForegroundColor Green
        }
        else {
            Write-Host "Creating user '$UserName'..." -ForegroundColor Cyan
            $SecurePassword = ConvertTo-SecureString $UserPassword -AsPlainText -Force
            New-LocalUser -Name $UserName -Password $SecurePassword -FullName $UserName -Description "Lab administrator account" -PasswordNeverExpires
            Write-Host "User '$UserName' created successfully" -ForegroundColor Green
        }
        return $true
    }
    catch {
        Write-Error "Failed to create/update user: $_"
        return $false
    }
}

# Function to create scheduled task
function Create-ScheduledTask {
    param(
        [string]$TaskName,
        [string]$TaskDescription,
        [string]$UserName,
        [string]$UserPassword
    )
    
    try {
        # Check if task already exists and remove it
        $existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($existingTask) {
            Write-Host "Scheduled task '$TaskName' already exists. Removing..." -ForegroundColor Yellow
            Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        }
        
        Write-Host "Creating scheduled task '$TaskName'..." -ForegroundColor Cyan
        
        # Define the action - PowerShell running an infinite loop with sleep
        $Action = New-ScheduledTaskAction -Execute "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
            -Argument '-NoProfile -WindowStyle Hidden -Command "while($true) { Start-Sleep -Seconds 300 }"'
        
        # Define the trigger - at logon for the specific user
        $Trigger = New-ScheduledTaskTrigger -AtLogOn -User $UserName
        
        # Define the principal (user context) - interactive token, limited privileges
        $Principal = New-ScheduledTaskPrincipal -UserId $UserName -LogonType InteractiveToken -RunLevel Limited
        
        # Define settings
        $Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Days 0)
        
        # Register the scheduled task
        Register-ScheduledTask -TaskName $TaskName `
            -Description $TaskDescription `
            -Action $Action `
            -Trigger $Trigger `
            -Principal $Principal `
            -Settings $Settings `
            -User $UserName `
            -Password $UserPassword `
            -Force
        
        # Enable the task (should already be enabled, but making sure)
        Enable-ScheduledTask -TaskName $TaskName | Out-Null
        
        Write-Host "Scheduled task '$TaskName' created successfully" -ForegroundColor Green
        return $true
    }
    catch {
        Write-Error "Failed to create scheduled task: $_"
        return $false
    }
}

# Main execution
Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "Lab Admin Setup Script" -ForegroundColor Cyan
Write-Host "========================================`n" -ForegroundColor Cyan

# Step 1: Create the user
if (Create-LocalUser -UserName $Username -UserPassword $Password) {
    Write-Host "`n[✓] User creation completed" -ForegroundColor Green
}
else {
    Write-Error "User creation failed. Exiting..."
    exit 1
}

# Step 2: Create the scheduled task
if (Create-ScheduledTask -TaskName $TaskName -TaskDescription $Description -UserName $Username -UserPassword $Password) {
    Write-Host "`n[✓] Scheduled task creation completed" -ForegroundColor Green
}
else {
    Write-Error "Scheduled task creation failed. Exiting..."
    exit 1
}

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "Setup Complete!" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "`nUser: $Username" -ForegroundColor White
Write-Host "Task: $TaskName" -ForegroundColor White
Write-Host "`nThe task will start automatically when $Username logs in." -ForegroundColor Yellow
Write-Host "To verify, run: Get-ScheduledTask -TaskName '$TaskName'" -ForegroundColor Yellow
Write-Host "`n"
