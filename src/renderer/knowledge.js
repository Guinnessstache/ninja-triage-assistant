/**
 * Built-in triage knowledge base.
 * Rule-based matching over ticket subject/description/tags that produces
 * diagnosis + rectification guidance without needing the LLM. The LLM chat
 * receives the top matches as context for smarter, ticket-specific advice.
 *
 * Works both in the browser (globalThis.TriageRules) and in Node (module.exports)
 * so it can be unit-tested from the CLI.
 */
(function (root) {
  'use strict';

  const RULES = [
    {
      id: 'disk-space',
      title: 'Low / full disk space',
      category: 'Storage',
      keywords: ['disk space', 'disk full', 'out of space', 'storage full', 'not enough space', 'low disk', 'c: drive', 'c drive', 'drive full', 'drive almost full', 'disk capacity', 'free space', 'no space left'],
      diagnosis: [
        'Confirm which drive is full and by how much (Win+X -> Disk Management, or `Get-PSDrive C`).',
        'Check the biggest consumers (see commands) - typical offenders: Windows Update cache (C:\\Windows\\SoftwareDistribution), temp folders, hibernation file, user Downloads, browser caches, shadow copies, huge log files.',
        'If the machine is backed up, verify backup/restore points or VSS store are not hoarding space on the local disk.'
      ],
      fixes: [
        'Run Disk Cleanup including "Windows Update Cleanup" and previous Windows installations: `cleanmgr /sageset:1` then `cleanmgr /sagerun:1`.',
        'Clear temp folders: `Remove-Item $env:TEMP\* -Recurse -Force -ErrorAction SilentlyContinue` and `C:\Windows\Temp`.',
        'Move/compress user data (Downloads, Desktop, Documents) to server/SharePoint per policy.',
        'Disable hibernation if not needed: `powercfg /h off` (frees hiberfil.sys).',
        'Trim VSS shadow copies: `vssadmin resize shadowstorage /for=C: /on=C: /maxsize=5%`.',
        'If the user legitimately needs more space, raise a storage/hardware upgrade ticket instead of deleting business data.'
      ],
      commands: [
        { label: 'Largest folders on C:', code: 'Get-ChildItem C:\ -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { $s=(Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; [pscustomobject]@{Folder=$_.FullName;SizeGB=[math]::Round($s/1GB,2)} } | Sort-Object SizeGB -Descending | Select-Object -First 10' },
        { label: 'Disk free space', code: 'Get-PSDrive -PSProvider FileSystem | Select-Object Name,@{n="FreeGB";e={[math]::Round($_.Free/1GB,1)}},@{n="UsedGB";e={[math]::Round($_.Used/1GB,1)}}' }
      ],
      escalate: 'Escalate to hardware/procurement if the disk is >90% full after cleanup and the role requires more space - propose SSD upgrade or migrated storage.'
    },
    {
      id: 'printer',
      title: 'Printer offline / printing problems',
      category: 'Peripherals',
      keywords: ['printer', 'printing', 'print job', 'cant print', "can't print", 'unable to print', 'print spooler', 'toner', 'offline printer', 'print queue', 'stuck print', 'printer offline'],
      diagnosis: [
        'Is the printer online on the network? Print a config/network page from the printer panel and note its IP.',
        'Can the PC reach the printer? `Test-Connection <printer-ip>` and `Test-NetConnection <printer-ip> -Port 9100`.',
        'Check the queue for stuck jobs and spooler state: `Get-Service Spooler`.',
        'Verify the default printer and that "Use Printer Offline" is not checked; confirm the port IP still matches (WSD ports drift).'
      ],
      fixes: [
        'Clear stuck jobs: `Stop-Service Spooler; Remove-Item C:\Windows\System32\spool\PRINTERS\* -Force; Start-Service Spooler`.',
        'Remove and re-add the printer using a Standard TCP/IP port pinned to the printer IP (prevents WSD/IP-drift offline issues).',
        'Update/reinstall the driver from the manufacturer (prefer vendor package over inbox driver).',
        'Reserve the printer IP in DHCP or set a static IP outside the pool.',
        'For shared printers, verify the host PC/server is online and shares accessible.'
      ],
      commands: [
        { label: 'Restart spooler, list printers', code: 'Restart-Service Spooler -Force; Get-Printer | Select-Object Name,PrinterStatus,WorkOffline' },
        { label: 'Test printer connectivity', code: 'Test-NetConnection <PRINTER_IP> -Port 9100' }
      ],
      escalate: 'Escalate to facilities/hardware vendor for consumables or hardware errors (fuser, paper feed) or end-of-life devices.'
    },
    {
      id: 'vpn',
      title: 'VPN connectivity issues',
      category: 'Network',
      keywords: ['vpn', 'vpn disconnect', 'vpn tunnel', 'vpn error', 'globalprotect', 'wireguard', 'openvpn', 'anyconnect', 'pulse secure', 'always-on vpn'],
      diagnosis: [
        'Identify the VPN product and capture the exact error text/screenshot.',
        'Reachability: `Test-NetConnection <vpn-gateway> -Port <port>`; is general internet working?',
        'Auth factors: expired password, MFA desync, expired client certificate, locked account.',
        'Recent changes: firewall rules, gateway cert renewal, client version after OS update.',
        'Client logs: WireGuard - is there a handshake? AnyConnect/OpenVPN - export the log.'
      ],
      fixes: [
        'WireGuard: verify peer public key, endpoint, allowed IPs; toggle the tunnel; regenerate keys only if compromised.',
        'Certificate VPNs: re-enroll/renew the client certificate (auto-enrollment or manual profile reinstall).',
        'Reinstall/upgrade the VPN client to the current version and re-apply the config profile.',
        'Reset network stack if other connectivity is broken: `netsh winsock reset; netsh int ip reset; ipconfig /flushdns` then reboot.',
        'MFA issues: re-enroll the authenticator; verify device time sync (`w32tm /resync`).'
      ],
      commands: [
        { label: 'Gateway reachability', code: 'Test-NetConnection <VPN_GATEWAY_HOST> -Port <PORT>' },
        { label: 'Reset network stack (reboot after)', code: 'netsh winsock reset && netsh int ip reset && ipconfig /flushdns' }
      ],
      escalate: 'Escalate to network/security if the gateway is down, org-wide certs expired, or multiple users report the same failure.'
    },
    {
      id: 'internet-dns',
      title: 'No internet / DNS / general network failure',
      category: 'Network',
      keywords: ['no internet', 'internet not working', 'cant browse', "can't browse", 'dns', 'name resolution', 'website not loading', 'network disconnected', 'no network', 'ethernet', 'limited connectivity', 'unidentified network', 'default gateway'],
      diagnosis: [
        'Establish scope: one device, one user, one office, or everyone? `Test-Connection 8.8.8.8`, then `Resolve-DnsName google.com`, then browse by IP vs by name.',
        'Check `ipconfig /all`: APIPA (169.254.x.x) means DHCP failure; missing default gateway means L3/routing issue.',
        'Isolate DNS: `nslookup google.com 1.1.1.1` vs configured DNS server.',
        'Check switch port/AP health, VLAN assignment, and Wi-Fi signal if wireless.',
        'Proxy: verify WPAD/PAC settings after rebuilds or OS updates.'
      ],
      fixes: [
        'Renew DHCP lease: `ipconfig /release && ipconfig /renew`; `netsh int ip reset` + reboot if the stack is wedged.',
        'Flush DNS: `ipconfig /flushdns`; fix DNS server forwarders or set an approved resolver on the client.',
        'DHCP failures: check scope exhaustion, rogue DHCP (`arp -a` gateway MAC), or switch port VLAN misconfig.',
        'Wi-Fi: forget/rejoin SSID, update wireless driver, check AP health/channel congestion.',
        'Cabled: swap cable/port; open a facilities ticket for bad in-wall runs.'
      ],
      commands: [
        { label: 'Full connectivity test', code: 'ipconfig /all; Test-Connection 8.8.8.8 -Count 4; Resolve-DnsName google.com; nslookup google.com 1.1.1.1' },
        { label: 'Renew lease + flush DNS', code: 'ipconfig /release && ipconfig /renew && ipconfig /flushdns' }
      ],
      escalate: 'Escalate to the network team/ISP if multiple sites or the uplink are affected, or hardware (switch/AP/modem) replacement is needed.'
    },
    {
      id: 'wifi',
      title: 'Wi-Fi connectivity problems',
      category: 'Network',
      keywords: ['wi-fi', 'wifi', 'wireless', 'wlan', 'wi fi keeps dropping', 'weak signal', 'connect to wi-fi', 'ssid'],
      diagnosis: [
        'Signal and association: `netsh wlan show interfaces`.',
        'Does the adapter get an IP on the Wi-Fi network? (`ipconfig`)',
        'Auth failures: wrong passphrase, 802.1X certificate issues, MAC filtering.',
        'Driver state/date: `netsh wlan show drivers`.'
      ],
      fixes: [
        'Forget and rejoin: `netsh wlan delete profile name="<SSID>"` then reconnect.',
        'Update/rollback the wireless driver from the OEM.',
        'Enterprise Wi-Fi: re-enroll the certificate profile; verify the account is not locked.',
        'Disable adapter power saving: Device Manager -> Wi-Fi adapter -> Power Management.',
        'Coverage issues: add/move AP, prefer 5 GHz where signal is strong.'
      ],
      commands: [
        { label: 'Wi-Fi status', code: 'netsh wlan show interfaces; netsh wlan show profiles' },
        { label: 'Reconnect profile', code: 'netsh wlan connect name="<SSID_PROFILE>"' }
      ],
      escalate: 'Escalate for a site survey / additional AP purchase when coverage is genuinely insufficient.'
    },
    {
      id: 'slow-performance',
      title: 'Slow computer / general performance',
      category: 'Performance',
      keywords: ['slow', 'freezing', 'freezes', 'hangs', 'laggy', 'performance', 'takes forever', 'not responding', 'high cpu', 'high memory', 'sluggish', 'boot slow', 'startup slow'],
      diagnosis: [
        'Pattern: slow at boot, in specific apps, or system-wide? Since when, after any update/install?',
        'Task Manager: CPU/Memory/Disk saturation. 100% disk with low throughput usually means a dying HDD or AV scan storm.',
        'Per-process resource use; startup apps; browser tab sprawl.',
        'Hardware baseline: `Get-PhysicalDisk | Select FriendlyName,HealthStatus`; RAM vs workload; thermals/throttling on laptops.'
      ],
      fixes: [
        'Disable unnecessary startup apps and audit scheduled tasks.',
        'Mechanical HDD -> clone to SSD (biggest single win).',
        'RAM upgrade when idle memory pressure is chronically >85%.',
        'Malware scan if usage is unexplained: `Start-MpScan -ScanType FullScan` or Defender Offline.',
        'OS repair: `sfc /scannow` and `DISM /Online /Cleanup-Image /RestoreHealth`.',
        'Clean fans/vents on thermally throttled machines.'
      ],
      commands: [
        { label: 'Disk health', code: 'Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus' },
        { label: 'OS file repair', code: 'sfc /scannow; DISM /Online /Cleanup-Image /RestoreHealth' },
        { label: 'Top CPU consumers', code: 'Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name,CPU,@{n="RAM_MB";e={[math]::Round($_.WorkingSet64/1MB,0)}}' }
      ],
      escalate: 'Escalate to hardware refresh (SSD/RAM) via procurement when diagnostics show component aging rather than a software cause.'
    },
    {
      id: 'bsod',
      title: 'Blue screen / unexpected restarts / crashes',
      category: 'Stability',
      keywords: ['blue screen', 'bsod', 'stop code', 'crash', 'unexpected restart', 'randomly restart', 'randomly reboot', 'keeps rebooting', 'keeps restarting', 'reboots randomly', 'kernel', 'critical process died', 'irql', 'unexpected shutdown', 'system crash', 'hard lockup'],
      diagnosis: [
        'Capture the stop code from minidumps (`C:\Windows\Minidump`) - analyze with WinDbg (`!analyze -v`).',
        'Event Viewer: Kernel-Power 41 and BugCheck 1001 events around incident times.',
        'Recent changes: GPU/storage/network driver, Windows update, new hardware, XMP/overclock.',
        'Hardware suspects: RAM (mdsched/MemTest86), disk SMART, PSU/thermals.'
      ],
      fixes: [
        'Driver-caused: roll back or update the offending driver from the OEM; temporarily uninstall third-party AV for testing.',
        'Update BIOS/UEFI + chipset drivers - firmware fixes many BSODs.',
        'Memory test: `mdsched.exe` or overnight MemTest86; reseat/replace failing RAM.',
        'Repair OS: `sfc /scannow`, `DISM /Online /Cleanup-Image /RestoreHealth`.',
        'Failed hardware diagnostics -> replace component, restore from image/backup.'
      ],
      commands: [
        { label: 'Recent crash dumps', code: 'Get-ChildItem C:\Windows\Minidump\*.dmp -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 5 Name,LastWriteTime' },
        { label: 'BugCheck events', code: 'Get-WinEvent -FilterHashtable @{LogName="System"; Id=1001} -MaxEvents 10 -ErrorAction SilentlyContinue | Select-Object TimeCreated,Message' }
      ],
      escalate: 'Escalate to the hardware vendor with dump analysis if memory/storage errors are confirmed, or to engineering for reproducible app-specific crashes.'
    },
    {
      id: 'windows-update',
      title: 'Windows Update failures',
      category: 'OS Maintenance',
      keywords: ['windows update', 'update failed', 'pending update', 'update error', 'cumulative update', 'feature update', 'patch failed', 'kb5', 'reboot required'],
      diagnosis: [
        'Read the exact error code (0x80070xxx etc.) - the code determines the fix path.',
        'Update history: Settings -> Windows Update -> Update history.',
        'Verify free disk space (~20 GB on system volume) and correct date/time.',
        'Corporate-managed updates: check WSUS/Intune policy conflicts, paused updates, or declined KBs.'
      ],
      fixes: [
        'Reset update components: stop wuauserv/bits/cryptsvc, rename SoftwareDistribution and catroot2, restart services, retry.',
        'Run Settings -> Troubleshoot -> Windows Update.',
        'Failed feature update: Installation Assistant or ISO in-place upgrade (keep files & apps).',
        'Install the specific KB manually from the Update Catalog if the service keeps failing.',
        'Patch-managed fleets: verify the device sees the correct policy ring.'
      ],
      commands: [
        { label: 'Reset update components', code: 'net stop wuauserv; net stop bits; net stop cryptsvc; Remove-Item C:\Windows\SoftwareDistribution\Download\* -Recurse -Force -ErrorAction SilentlyContinue; net start wuauserv; net start bits; net start cryptsvc' },
        { label: 'Recent hotfixes', code: 'Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 10 HotFixId,InstalledOn' }
      ],
      escalate: 'Escalate to the patch-management owner if policy-driven or fleet-wide (possible bad KB - pause rollout rings).'
    },
    {
      id: 'outlook-email',
      title: 'Outlook / email client problems',
      category: 'Email',
      keywords: ['outlook', 'email not sending', 'email not receiving', 'cannot send email', "can't send email", '0x800', 'ost', 'pst', 'mail not syncing', 'send/receive', 'outlook crash'],
      diagnosis: [
        'Client or account? Test OWA/webmail - webmail works means client-side.',
        'Quota full? Mailbox rules silently moving/deleting mail? (Full mailboxes block sending.)',
        'Profile/OST health - does a fresh profile sync cleanly?',
        'Stale modern-auth tokens after password/MFA changes (looping credential prompts).',
        'Add-ins: `outlook.exe /safe` - if fine, an add-in (AV, CRM, Adobe) is the culprit.'
      ],
      fixes: [
        'Rebuild the OST: close Outlook, rename the .ost, let it re-sync. Repair .pst with scanpst.exe.',
        'Clear cached Office credentials (Credential Manager) and re-authenticate.',
        'Disable suspect COM add-ins one at a time (File -> Options -> Add-ins).',
        'Repair Office: Settings -> Apps -> Modify -> Quick/Online Repair.',
        'Mail-flow issues to specific domains: check DNS/MX, relay/auth settings.'
      ],
      commands: [
        { label: 'Outlook safe mode', code: 'outlook.exe /safe' },
        { label: 'Locate OST/PST', code: 'Get-ChildItem $env:LOCALAPPDATA\Microsoft\Outlook\*.ost,$env:USERPROFILE\Documents\*.pst -ErrorAction SilentlyContinue | Select-Object FullName,@{n="GB";e={[math]::Round($_.Length/1GB,2)}},LastWriteTime' }
      ],
      escalate: 'Escalate to the email/tenant admin for transport rules, mail flow, Exchange licensing, or compromise indicators.'
    },
    {
      id: 'email-delivery',
      title: 'Email not delivering / quarantine / spam filtering',
      category: 'Email',
      keywords: ['email bounced', 'not delivering', 'quarantine', 'spam filter', 'blocked email', 'mail flow', 'dkim', 'dmarc', 'spf', 'junk folder', 'ndr'],
      diagnosis: [
        'Get the bounce/NDR text - the SMTP 5xx code identifies the rejecting system and reason.',
        'Message trace (M365: EAC -> Mail flow -> Message trace): accepted / quarantined / failed?',
        'Sender domain records: SPF, DKIM, DMARC (`Resolve-DnsName <domain> -Type TXT`).',
        'Recipient-org blocking (blocklists/reputation) vs your own rules (transport rules, safe/unsafe senders).'
      ],
      fixes: [
        'Fix SPF/DKIM/DMARC records to the provider\'s current values.',
        'Release from quarantine and allow-list the sender tenant-wide if legitimate.',
        'Submit false positives to the filter vendor; user education on junk reporting.',
        'LOB relay mail: confirm SMTP auth/connector and outbound IP registration.'
      ],
      commands: [
        { label: 'Check SPF/DKIM/DMARC', code: 'Resolve-DnsName <DOMAIN> -Type TXT; Resolve-DnsName selector1._domainkey.<DOMAIN> -Type TXT -ErrorAction SilentlyContinue' }
      ],
      escalate: 'Escalate to the email admin/tenant owner for connector, gateway filtering, or DNS changes you are not permitted to make.'
    },
    {
      id: 'password-account',
      title: 'Password reset / account lockout / MFA',
      category: 'Identity',
      keywords: ['password', 'locked out', 'account locked', 'reset password', 'mfa', 'authenticator', '2fa', 'two factor', 'forgot password', 'account disabled', 'sign-in blocked'],
      diagnosis: [
        'Verify identity per policy before any reset (manager approval, callback, ID).',
        'Find the lockout source: DC event 4740 (caller machine) or Entra sign-in logs - lockouts are usually one stale device/service with an old password.',
        'MFA: device time drift, replaced phone, re-enrollment needed.',
        'Account expired/disabled by leaver or expiry policy?'
      ],
      fixes: [
        'Unlock after identifying the source; force password change if compromise suspected.',
        'Re-enroll MFA: clear methods, user re-registers via SSPR/security info.',
        'Hunt stale credentials: phones, scan-to-email MFPs, task schedulers, mapped drives, saved credentials.',
        'Hybrid sync issues: `Start-ADSyncSyncCycle -PolicyType Delta`; verify connector health.'
      ],
      commands: [
        { label: 'Lockout source (on DC)', code: 'Get-WinEvent -FilterHashtable @{LogName="Security"; Id=4740} -MaxEvents 20 | ForEach-Object { $_.Message } | Select-String "Account Name|Caller Machine" -Context 0,1' },
        { label: 'Force Entra sync', code: 'Start-ADSyncSyncCycle -PolicyType Delta' }
      ],
      escalate: 'Escalate to security on credential-stuffing patterns, impossible travel, or suspicious sign-ins - preserve logs BEFORE resetting.'
    },
    {
      id: 'login-auth',
      title: 'Cannot log in to Windows / domain auth problems',
      category: 'Identity',
      keywords: ['cannot log in', 'cant log in', 'login failed', 'domain trust', 'no logon servers', 'temporary profile', 'user profile', 'pin not working', 'windows hello'],
      diagnosis: [
        'Exact error: "trusted domain cannot be contacted", temporary profile, bad credentials, or PIN/Hello failure?',
        'DC path & time: `nltest /sc_verify:<domain>`, `w32tm /query /status` (Kerberos breaks with >5min skew).',
        'Domain join state: `Test-ComputerSecureChannel -Verbose`.',
        'Profile corruption: look for profile .bak folders and events 1511/1515.'
      ],
      fixes: [
        'Re-secure channel: `Test-ComputerSecureChannel -Repair -Credential <domain\\admin>` or rejoin domain.',
        'Fix time sync: `w32tm /resync /force`.',
        'Temporary profile: sign out/in; if corrupt, rebuild profile and migrate data (never delete without backup).',
        'Windows Hello: remove/re-register PIN; check TPM (`tpmtool getdeviceinformation`).'
      ],
      commands: [
        { label: 'Trust verification', code: 'nltest /sc_verify:<DOMAIN>; Test-ComputerSecureChannel -Verbose' },
        { label: 'Time sync fix', code: 'w32tm /resync /force; w32tm /query /status' }
      ],
      escalate: 'Escalate to AD/identity team for trust failures, DC replication, or GPO conflicts.'
    },
    {
      id: 'software-install',
      title: 'Software install / access request',
      category: 'Requests',
      keywords: ['install software', 'install application', 'install office', 'install microsoft', 'need software', 'software request', 'installation package', 'deploy app', 'uninstall software', 'request access to', 'reinstall', 'please install', 'can you install'],
      diagnosis: [
        'Is the software approved and licensed? Check the catalog and license pool first.',
        'Admin rights needed? Standard users cannot install - prefer company portal/RMM push over admin assist.',
        'Dependencies: .NET version, VC++ redist, reboot windows, AV exclusions.'
      ],
      fixes: [
        'Deploy via company software portal / Intune / NinjaOne software deployment.',
        'Silent installs where possible: `msiexec /i app.msi /qn /norestart`.',
        'Verify license assignment post-install; record the asset in RMM custom fields/CMDB.',
        'Unapproved requests: route to the owner with security/cost notes - do not install ad-hoc.'
      ],
      commands: [
        { label: 'Silent MSI install with log', code: 'msiexec /i "\\path\app.msi" /qn /norestart /l*v C:\Temp\install.log' }
      ],
      escalate: 'Escalate to procurement/management for new license purchases or software outside the approved catalog.'
    },
    {
      id: 'app-crash',
      title: 'Application crashes / will not open',
      category: 'Stability',
      keywords: ['application crashed', 'app crashed', 'stopped working', 'won\'t open', 'not opening', 'crashes on launch', 'crash', 'exception', 'fatal error', 'access violation', '0xc0000', 'not responding'],
      diagnosis: [
        'Reproduce; capture exact error text and when it started (after which update?).',
        'Event Viewer -> Application log: the faulting module name often identifies the culprit DLL/driver.',
        'Clean user profile / safe mode with networking to rule out profile or add-in corruption.',
        'Dependencies: .NET runtime, VC++ redist, AV/EDR blocking the binary.'
      ],
      fixes: [
        'Update the app; if it broke after an update, roll back and report to the vendor.',
        'Repair/reinstall: vendor repair tool, or uninstall -> reboot -> clean reinstall (clear leftover ProgramData/AppData config if corrupt).',
        'Reinstall .NET Desktop Runtime and VC++ redistributables.',
        'AV exclusion only with security-team approval if logs show blocking.',
        'Capture crashes for the vendor: `procdump -ma -e -w <app.exe> C:\Dumps`.'
      ],
      commands: [
        { label: 'Application errors', code: 'Get-WinEvent -FilterHashtable @{LogName="Application"; Level=2} -MaxEvents 15 | Select-Object TimeCreated,ProviderName,@{n="Msg";e={$_.Message.Substring(0,[Math]::Min(200,$_.Message.Length))}}' }
      ],
      escalate: 'Escalate to the vendor with dumps/logs if reproducible; declare an incident internally if a business-critical app blocks many users.'
    },
    {
      id: 'hardware-failure',
      title: 'Hardware failure (disk, RAM, battery, screen, power)',
      category: 'Hardware',
      keywords: ['hardware', 'hard drive failing', 'clicking', 'beeping', 'ram error', 'memory error', 'battery', 'screen flicker', 'cracked screen', 'broken keyboard', 'won\'t power on', 'no display', 'dead laptop', 'smart status'],
      diagnosis: [
        'Run vendor diagnostics first (Dell supportAssist/F12, HP PC Hardware Diagnostics, Lenovo Diagnostics) - fastest path to a part number.',
        'Disk SMART: `Get-PhysicalDisk | Select FriendlyName,HealthStatus` + CrystalDiskInfo (reallocated/pending sectors).',
        'RAM: mdsched.exe or MemTest86 for intermittent errors.',
        'Power: `powercfg /batteryreport`; Kernel-Power 41 for hard shutdowns.',
        'Record warranty/lease status and asset tag before ordering parts.'
      ],
      fixes: [
        'Back up user data FIRST if storage is failing - this outranks the repair.',
        'Raise vendor warranty/RMA with diagnostic results; request loaner if covered.',
        'Swap in loaner/spare to keep the user working.',
        'Post-repair: restore data/image, verify BitLocker keys escrowed, update asset records.',
        'Out of warranty: cost repair vs refresh and route to procurement approval.'
      ],
      commands: [
        { label: 'Storage health', code: 'Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus,OperationalStatus' },
        { label: 'Battery report', code: 'powercfg /batteryreport /output C:\Temp\battery.html; Invoke-Item C:\Temp\battery.html' }
      ],
      escalate: 'Escalate to procurement/vendor management for RMA, loaners, or refresh approval - hardware faults are not fixable at the desk beyond data protection.'
    },
    {
      id: 'malware-security',
      title: 'Malware / antivirus alert / suspicious activity',
      category: 'Security',
      keywords: ['virus', 'malware', 'ransomware', 'antivirus alert', 'defender alert', 'suspicious', 'phishing', 'infected', 'trojan', 'crypto miner', 'security warning', 'pup', 'potentially unwanted'],
      diagnosis: [
        'Treat as a potentially active incident: isolate the machine (disable NIC / NAC quarantine) before deep analysis.',
        'Identify the detection: AV product, detection name, file path, hash - check the hash in the security console/VirusTotal.',
        'Lateral indicators: unusual logons, new local admins, scheduled tasks, startup entries, odd outbound connections.',
        'Phishing: preserve original message with headers/attachments - never forward attachments between mailboxes.'
      ],
      fixes: [
        'Full scan: Microsoft Defender Offline or bootable MDSC; second-opinion scanner if policy allows.',
        'Confirmed ransomware: DO NOT pay or clean in place - preserve the disk, follow the IR plan, rebuild from known-good image.',
        'Reset credentials for any account used on the machine (assume theft).',
        'Block sender/URL org-wide; report to the filter vendor; user education.',
        'Rebuild instead of clean when rootkits/persistence exist or imaging is faster.'
      ],
      commands: [
        { label: 'Defender status', code: 'Get-MpComputerStatus | Select-Object AMServiceEnabled,AntivirusSignatureLastUpdated,QuickScanEndTime' },
        { label: 'Active connections', code: 'netstat -bano | Select-String ESTABLISHED' }
      ],
      escalate: 'ALWAYS escalate suspected ransomware/active compromise to the security lead immediately - contain first, preserve evidence, notify per contractual/reporting duties.'
    },
    {
      id: 'backup-failure',
      title: 'Backup failure / data recovery request',
      category: 'Backup & Recovery',
      keywords: ['backup failed', 'backup error', 'no backup', 'restore file', 'data loss', 'deleted file', 'accidentally deleted', 'recover data', 'backup job', 'shadow copy', 'restore point'],
      diagnosis: [
        'Backup failures: read the job log - full vs incremental, target, error text (credentials, target full, VSS writer failure, locked files).',
        'Target health: capacity, network path, agent state.',
        'VSS errors: `vssadmin list writers` - stalled writers are the classic cause.',
        'Recovery requests: confirm file, owner, last-known-good point; check OneDrive/SharePoint version history first - it may solve instantly.'
      ],
      fixes: [
        'Fix root cause (credential rotation, target expansion, exclude odd paths) then re-run/repair the job.',
        'Restore to a staging location, verify integrity, then hand over - never restore blindly over live data.',
        'Enable/verify previous versions or cloud file versioning going forward.',
        'Document recurring VSS/agent failures - the backup strategy likely needs adjusting.'
      ],
      commands: [
        { label: 'VSS writers health', code: 'vssadmin list writers' },
        { label: 'Shadow storage', code: 'vssadmin list shadowstorage' }
      ],
      escalate: 'Escalate to the backup admin/vendor for repeated job failures or missing/corrupt restore points - this is a business-continuity risk.'
    },
    {
      id: 'display-dock',
      title: 'Monitor / display / docking station issues',
      category: 'Peripherals',
      keywords: ['monitor', 'display', 'no signal', 'second screen', 'external monitor', 'docking station', 'dock', 'resolution', 'flickering screen', 'hdmi', 'displayport', 'usb-c monitor'],
      diagnosis: [
        'Test monitor and cable independently (different input/cable/source) to split monitor vs PC vs dock.',
        'Device Manager: display adapters / USB controllers error codes (Code 10/43 on docks is common).',
        'Win+P project mode; Settings -> System -> Display -> Detect.',
        'Dock firmware/driver currency - most "no second screen after update" cases fix with firmware + GPU driver updates.'
      ],
      fixes: [
        'Update GPU drivers and dock firmware via vendor tools.',
        'Power-cycle the dock (unplug power + host cable 30s) to clear wedged DP-alt/PD modes.',
        'Use certified cables rated for the resolution/refresh requested.',
        'Check GPU output limits and MST vs DP-alt-mode constraints for multi-monitor desks.',
        'RMA failing monitors/docks under warranty.'
      ],
      commands: [
        { label: 'List display devices', code: 'Get-PnpDevice -Class Monitor -ErrorAction SilentlyContinue | Select-Object FriendlyName,Status' }
      ],
      escalate: 'Escalate to procurement/vendor RMA for dead panels/docks; AV specialist team for meeting-room display setups.'
    },
    {
      id: 'peripherals-audio',
      title: 'Audio / webcam / USB peripheral problems',
      category: 'Peripherals',
      keywords: ['no sound', 'audio', 'microphone not working', 'webcam', 'camera not working', 'usb device not recognized', 'headset', 'speakers'],
      diagnosis: [
        'Device Manager error codes; try another port/cable/device to isolate.',
        'Default device selection in Windows AND in the app (Teams/Zoom keep their own choice).',
        'Privacy blocks: Settings -> Privacy -> Camera/Microphone access for desktop apps.',
        'Driver state; AV/EDR blocking camera.'
      ],
      fixes: [
        'Reinstall/update driver from the OEM (Realtek/Conexant audio, vendor webcam suites).',
        'Restart audio service: `Restart-Service Audiosrv`.',
        'USB not recognized: power-cycle port/hub, disable USB selective suspend, update chipset drivers.',
        'Reset the conferencing app device config if app-specific.',
        'Replace hardware under warranty if it fails self-test.'
      ],
      commands: [
        { label: 'Problem audio/camera devices', code: 'Get-PnpDevice -Class AudioEndpoint,Media,Camera -ErrorAction SilentlyContinue | Select-Object FriendlyName,Status,Problem | Where-Object Status -ne OK' },
        { label: 'Restart audio service', code: 'Restart-Service Audiosrv -Force' }
      ],
      escalate: 'Escalate for hardware replacement; conference-room AV goes to the AV specialist team.'
    },
    {
      id: 'onboarding',
      title: 'New starter / onboarding setup',
      category: 'Requests',
      keywords: ['new starter', 'new hire', 'onboarding', 'new employee', 'new laptop setup', 'day one', 'imaging request', 'provision device'],
      diagnosis: [
        'Ticket must have: start date, role, location, manager, required software list - missing info is the #1 onboarding delay.',
        'Check hardware stock/loaner, license availability, and identity provisioning status.'
      ],
      fixes: [
        'Work the onboarding checklist: asset imaged & enrolled (RMM/Intune), account + MFA enrolled, licenses assigned, mailbox + OneDrive/SharePoint provisioned, group memberships applied.',
        'Install role-standard software via deployment tooling; verify updates current and BitLocker key escrowed.',
        'Prepare desk: peripherals, signature, phone/extension, building access.',
        'Day-one validation: login, email, VPN, LOB apps, printing - close with the checklist attached.'
      ],
      commands: [],
      escalate: 'Escalate to the service desk lead if hardware/licenses are not procured before the start date - flag risk early, not on day one.'
    },
    {
      id: 'offboarding',
      title: 'Leaver / offboarding',
      category: 'Requests',
      keywords: ['leaver', 'offboarding', 'terminated', 'resigned', 'delete account', 'disable account', 'recover laptop', 'last day'],
      diagnosis: [
        'Confirm authorization from HR/manager before disabling anything; confirm cutoff date/time.',
        'Inventory data/assets: mailbox, drives, licensed devices, MFA methods, vault shares, SaaS accounts.'
      ],
      fixes: [
        'At cutoff: sign out all sessions, block sign-in, disable (not delete) account per retention policy, revoke tokens.',
        'Reset shared secrets the user knew (vaults, service accounts, API keys).',
        'Recover assets: preserve data, wipe/re-image, collect peripherals/badges; recycle licenses.',
        'Mailbox delegation/conversion per policy; no forwarding without written approval.',
        'Document everything for audit/compliance.'
      ],
      commands: [],
      escalate: 'Escalate to HR/compliance for retention decisions; same-day full cutoff with legal awareness for high-risk departures.'
    },
    {
      id: 'license-subscription',
      title: 'License / subscription expiry or missing entitlement',
      category: 'Requests',
      keywords: ['license expired', 'subscription expired', 'no license', 'licensing error', 'product key', 'activation', 'beyond license', 'user beyond', 'seat available'],
      diagnosis: [
        'Identify product and exact licensing error - "beyond license", expired subscription, and unassigned seat are different problems.',
        'Check tenant license assignment / vendor portal for availability.',
        'Verify the signed-in identity is the licensed one (multiple identities/tokens cached).'
      ],
      fixes: [
        'Assign/remove the seat for the correct user; sign out/in the client to refresh tokens.',
        'Expired subscriptions: renew via procurement, re-assign; watch grace periods.',
        'Recycle licenses from stale/leaver accounts before purchasing more.',
        'Record license assignments in CMDB so renewals are predictable.'
      ],
      commands: [],
      escalate: 'Escalate to procurement/finance for purchase or renewal approvals; tenant global admin for assignment rights you lack.'
    },
    {
      id: 'remote-access',
      title: 'Remote desktop / remote support session issues',
      category: 'Remote Support',
      keywords: ['remote desktop', 'rdp', 'remote control', 'teamviewer', 'screen connect', 'remote session', 'cant connect remotely', 'remote support', 'remote tool'],
      diagnosis: [
        'Which tool? (RDP, NinjaOne Remote, TeamViewer, AnyDesk, etc.) - each has distinct auth/agent failure modes.',
        'Target reachable? Power state, network, RMM agent service running, UAC prompts blocking unattended access.',
        'Auth: expired credentials, NLA requirement, gateway/relay config.',
        'RDP specifics: licensing/CAL expiry; "identity authentication failed" is usually credentials/CredSSP.'
      ],
      fixes: [
        'RMM agent: verify service running and device online in the console; restart agent or push wake-on-LAN.',
        'RDP: enable on target (System -> Remote settings), verify firewall rule "Remote Desktop", check NLA and cred type.',
        'Re-pair/reinstall remote tools with fresh IDs/tokens when pairing fails.',
        'For unattended access: confirm the device is not sleeping (power settings) and credentials vault entries are current.'
      ],
      commands: [
        { label: 'Check RDP enabled + firewall', code: 'Get-ItemProperty "HKLM:\\System\\CurrentControlSet\\Control\\Terminal Server" -Name fDenyTSConnections; Get-NetFirewallRule -DisplayGroup "Remote Desktop" -ErrorAction SilentlyContinue | Select-Object DisplayName,Enabled' },
        { label: 'RMM agent service', code: 'Get-Service | Where-Object {$_.Name -match "ninja|teamviewer|anydesk"} | Select-Object Name,Status' }
      ],
      escalate: 'Escalate to the remote-tooling owner for tenant-wide relay/gateway failures or licensing problems.'
    },
    {
      id: 'teams-voip',
      title: 'Teams / phone / VoIP problems',
      category: 'Collaboration',
      keywords: ['teams', 'microsoft teams', 'softphone', 'voip', 'no dial tone', 'calls dropping', 'one way audio', 'teams meeting audio', 'conference', 'headset teams'],
      diagnosis: [
        'Scope: one user, one site, or tenant-wide? Check the provider status page (Teams/M365 admin center health).',
        'Network path: QoS/markings, UDP blocked, jitter - `Test-NetConnection sb.msftaccproxy...` is less useful than the Teams admin call quality dashboard.',
        'Client: cache state, version, graphics rendering issues.',
        'Device: PSTN gateway/SIP trunk registration for on-prem telephony.'
      ],
      fixes: [
        'Clear Teams cache: quit Teams, delete `%appdata%\Microsoft\Teams\cache\*` (classic) or reset via `teams.exe /reset`... for new Teams: Settings -> Apps -> Teams -> Reset.',
        'Reinstall/update the Teams client; test web Teams to isolate client vs account.',
        'Sign out/in to refresh tokens and licensing assignment.',
        'VoIP: verify SIP trunk/gateway registration, DNS for UC services, and firewall rules for media ports.',
        'Check Teams admin call quality records for the user\'s network path.'
      ],
      commands: [
        { label: 'Reset new Teams client', code: 'Get-AppxPackage *MSTeams* | Reset-AppxPackage' },
        { label: 'Clear classic Teams cache', code: 'Stop-Process -Name teams -Force -ErrorAction SilentlyContinue; Remove-Item "$env:APPDATA\Microsoft\Teams\cache" -Recurse -Force -ErrorAction SilentlyContinue' }
      ],
      escalate: 'Escalate to the telephony/collab admin for trunk, routing, or tenant-wide Teams incidents.'
    },
    {
      id: 'bitlocker-encryption',
      title: 'BitLocker / encryption recovery',
      category: 'Security',
      keywords: ['bitlocker', 'recovery key', 'reboot required', 'encryption prompt', 'tpm', 'recovery mode', 'blue bitlocker screen'],
      diagnosis: [
        'Is it the BitLocker recovery screen at boot? Note the key ID shown and match it to the escrowed key (Entra ID / AD backup / RMM custom field).',
        'Why now: BIOS/UEFI change, TPM update, Secure Boot state change, or Windows update - all can trip TPM measurements.',
        'Check protection state on other machines: `manage-bde -status`.'
      ],
      fixes: [
        'Provide the correct 48-digit recovery key from escrow after identity verification; NEVER share keys over insecure channels.',
        'After unlock: `Suspend-BitLocker -MountPoint C: -RebootCount 1`, apply the firmware/BIOS change, then resume protection.',
        'If no key exists anywhere: data is unrecoverable - escalate immediately to management for the wipe/replace decision.',
        'Verify escrow completeness fleet-wide afterwards (management portal -> device encryption report).'
      ],
      commands: [
        { label: 'BitLocker status', code: 'manage-bde -status' },
        { label: 'Find recovery key (AD-stored)', code: 'Get-AdComputer -ErrorAction SilentlyContinue; # or in Entra: Devices -> Blade -> Recovery keys' }
      ],
      escalate: 'Escalate to security/management when no recovery key is escrowed - this is a potential data-loss incident.'
    },
    {
      id: 'general-triage',
      title: 'General triage (no specific pattern matched)',
      category: 'General',
      keywords: [],
      fallback: true,
      diagnosis: [
        'Clarify with the requester: what exactly happens, what changed recently, who/what is affected, and exact error text or screenshots.',
        'Establish scope and impact: single user, single device, or service-affecting? Set priority accordingly.',
        'Check RMM for device health: online/offline, disk, memory, pending reboots, recent alerts, last seen.',
        'Search the KB and past tickets for the same symptom/device - recurring issues often have a known fix.'
      ],
      fixes: [
        'Reproduce or gather evidence first (screenshots, event logs, resource usage) before changing anything.',
        'Apply the simplest safe fix first; change one thing at a time and verify.',
        'Document findings and resolution steps on the ticket for future triage.',
        'If stuck, use the AI chat panel with this ticket loaded - it can suggest next diagnostic steps from the gathered evidence.'
      ],
      commands: [
        { label: 'Device snapshot (PowerShell, run as admin)', code: 'Get-ComputerInfo | Select-Object CsName,OsName,OsVersion,OsLastBootUpTime; Get-PSDrive C | Select-Object Free,GZ; Get-Service | Where-Object Status -eq "Stopped" -and StartType -eq "Automatic" | Select-Object Name' }
      ],
      escalate: 'Escalate per your matrix when: impact is service-wide, security is suspected, or the issue exceeds your tier after documented troubleshooting.'
    }
  ];

  const regexCache = new Map();

  /**
   * Build a matcher for a keyword: matches at the start of a word (or after a
   * non-alphanumeric char) and allows the keyword to be a prefix of longer
   * words ("crash" -> "crashes", "0x800" -> "0x8004010F") without matching
   * inside unrelated words ("ost" must not match "almost").
   */
  function keywordRegex(kw) {
    let re = regexCache.get(kw);
    if (!re) {
      const escaped = kw.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      re = new RegExp(`(?<![a-z0-9])${escaped}`);
      regexCache.set(kw, re);
    }
    return re;
  }

  function keywordHits(text, kw) {
    return keywordRegex(kw).test(text);
  }

  /**
   * Score the rules against a ticket.
   * @param {{subject?:string, description?:string, tags?:string|string[], status?:string, priority?:string, severity?:string}} ticket
   * @returns {Array<{rule:object, score:number, matched:string[], confidence:string}>} ranked matches
   */
  function analyzeTicket(ticket) {
    const tags = Array.isArray(ticket.tags) ? ticket.tags.join(' ') : (ticket.tags || '');
    const subject = String(ticket.subject || '').toLowerCase();
    const body = String(ticket.description || '').toLowerCase();
    const meta = `${tags} ${ticket.priority || ''} ${ticket.severity || ''}`.toLowerCase();

    const scored = [];
    for (const rule of RULES) {
      if (rule.fallback) continue;
      let score = 0;
      const matched = [];
      for (const kw of rule.keywords) {
        const k = kw.toLowerCase();
        let hits = 0;
        if (keywordHits(subject, k)) hits += 2; // subject matches weigh double
        if (keywordHits(body, k)) hits += 1;
        if (keywordHits(meta, k)) hits += 1;
        if (hits > 0) { score += hits; matched.push(kw); }
      }
      if (score > 0) {
        scored.push({ rule, score, matched, confidence: confidenceFor(score) });
      }
    }
    scored.sort((a, b) => b.score - a.score);
    const top = scored.slice(0, 3);
    if (top.length === 0) {
      const fallback = RULES.find((r) => r.fallback);
      top.push({ rule: fallback, score: 0, matched: [], confidence: 'low' });
    }
    return top;
  }

  function confidenceFor(score) {
    if (score >= 4) return 'high';
    if (score >= 2) return 'medium';
    return 'low';
  }

  /** Build a compact text briefing of the matches, for the LLM system prompt. */
  function guidanceToText(matches) {
    return matches.map((m, i) => {
      const r = m.rule;
      const lines = [
        `### Guidance match ${i + 1}: ${r.title} (category: ${r.category}, confidence: ${m.confidence})`,
        m.matched.length ? `Matched terms: ${m.matched.join(', ')}` : 'No specific keywords matched - generic triage path.',
        'Diagnosis:',
        ...r.diagnosis.map((s) => `- ${s}`),
        'Rectification steps:',
        ...r.fixes.map((s) => `- ${s}`)
      ];
      if (r.commands && r.commands.length) {
        lines.push('Useful commands:', ...r.commands.map((c) => `- ${c.label}: ${c.code}`));
      }
      if (r.escalate) lines.push(`Escalation: ${r.escalate}`);
      return lines.join('\n');
    }).join('\n\n');
  }

  const api = { RULES, analyzeTicket, guidanceToText, confidenceFor };
  root.TriageRules = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
