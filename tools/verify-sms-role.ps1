param(
    [string]$Apk = (Join-Path $PSScriptRoot '..\build\app\outputs\apk\alpha\debug\app-alpha-debug.apk'),
    [string]$ApkAnalyzer
)

$ErrorActionPreference = 'Stop'
if (!$ApkAnalyzer) {
    $command = Get-Command apkanalyzer.bat -ErrorAction SilentlyContinue
    if ($command) {
        $ApkAnalyzer = $command.Source
    } else {
        $sdk = $env:ANDROID_HOME
        if (!$sdk) { $sdk = $env:ANDROID_SDK_ROOT }
        if (!$sdk) { $sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
        $ApkAnalyzer = Join-Path $sdk 'cmdline-tools\latest\bin\apkanalyzer.bat'
    }
}
if (!(Test-Path -LiteralPath $ApkAnalyzer -PathType Leaf)) {
    throw 'Install Android SDK Command-line Tools (latest), or pass -ApkAnalyzer with the path to apkanalyzer.bat.'
}

$apkPath = (Resolve-Path -LiteralPath $Apk).Path
$xml = & $ApkAnalyzer manifest print $apkPath
if ($LASTEXITCODE -ne 0) { throw 'apkanalyzer could not read the packaged manifest.' }
[xml]$manifest = $xml -join [Environment]::NewLine
$android = 'http://schemas.android.com/apk/res/android'
$ns = [System.Xml.XmlNamespaceManager]::new($manifest.NameTable)
$ns.AddNamespace('android', $android)
if ($manifest.DocumentElement.GetAttribute('package') -cne 'com.bluebubbles.messaging.alpha') {
    throw 'Expected the separately installable com.bluebubbles.messaging.alpha package.'
}
foreach ($permission in 'SEND_SMS', 'RECEIVE_SMS', 'READ_SMS', 'RECEIVE_MMS') {
    if (!$manifest.SelectSingleNode("/manifest/uses-permission[@android:name='android.permission.$permission']", $ns)) {
        throw "Missing uses-permission: $permission"
    }
}

$smsQuery = "/manifest/queries/intent/action[@android:name='android.provider.Telephony.SMS_DELIVER']"
if (!$manifest.SelectSingleNode($smsQuery, $ns)) {
    throw 'Missing SMS_DELIVER package visibility query.'
}

function Assert-RoleComponent {
    param([string]$Kind, [string]$Class, [string]$Action, [string]$Permission,
          [string[]]$Schemes = @(), [string[]]$Categories = @(), [string]$MimeType)

    $component = $manifest.SelectSingleNode("/manifest/application/$Kind[@android:name='com.bluebubbles.messaging.$Class']", $ns)
    if (!$component -or $component.GetAttribute('exported', $android) -cne 'true' -or
        $component.GetAttribute('enabled', $android) -ceq 'false') {
        throw "Missing, disabled, or unexported role component: $Class"
    }
    if ($component.GetAttribute('permission', $android) -cne $Permission) {
        throw "Unexpected component permission on $Class (expected '$Permission')."
    }

    # Keep every requirement on the same intent filter for this component.
    $filter = "intent-filter[action[@android:name='$Action']]"
    foreach ($scheme in $Schemes) { $filter += "[data[@android:scheme='$scheme']]" }
    foreach ($category in $Categories) { $filter += "[category[@android:name='android.intent.category.$category']]" }
    if ($MimeType) { $filter += "[data[@android:mimeType='$MimeType']]" }
    if (!$component.SelectSingleNode($filter, $ns)) { throw "Incomplete $Action filter on $Class." }
    Write-Output "Verified $Action on $Class"
}

Assert-RoleComponent -Kind activity -Class MainActivity -Action android.intent.action.VIEW -Schemes @('sms', 'smsto') -Categories @('DEFAULT', 'BROWSABLE')
$schemes = 'sms', 'smsto', 'mms', 'mmsto'
Assert-RoleComponent -Kind activity -Class MainActivity -Action android.intent.action.SENDTO -Schemes $schemes -Categories DEFAULT,BROWSABLE
Assert-RoleComponent -Kind service -Class services.sms.SmsQuickReplyService -Action android.intent.action.RESPOND_VIA_MESSAGE -Permission android.permission.SEND_RESPOND_VIA_MESSAGE -Schemes $schemes -Categories DEFAULT
Assert-RoleComponent -Kind receiver -Class services.sms.SmsInboxReceiver -Action android.provider.Telephony.SMS_DELIVER -Permission android.permission.BROADCAST_SMS
Assert-RoleComponent -Kind receiver -Class services.sms.MmsNotificationReceiver -Action android.provider.Telephony.WAP_PUSH_DELIVER -Permission android.permission.BROADCAST_WAP_PUSH -MimeType application/vnd.wap.mms-message
Write-Output "Default SMS role manifest checks passed for $apkPath"
