# =====================================================================
# TP1 - Annuaire : creation des OU, groupes et comptes depuis un CSV
# Script idempotent : on peut le relancer sans creer de doublon.
# =====================================================================
Import-Module ActiveDirectory

$CsvPath = "C:\TP1\ECE_B2_WS_TP1_ANNEXE.csv"
$Domain = Get-ADDomain
$BaseDN = $Domain.DistinguishedName     # ex : DC=corp,DC=example,DC=com
$DnsRoot = $Domain.DNSRoot              # ex : corp.example.com

$Stats = @{ CREE = 0; EXISTE = 0; ERREUR = 0 }

function Log {
    param([string]$Etat, [string]$Message)
    $Stats[$Etat]++
    $Couleur = @{ CREE = 'Green'; EXISTE = 'Yellow'; ERREUR = 'Red' }[$Etat]
    Write-Host ("[{0}] {1}" -f $Etat.PadRight(6), $Message) -ForegroundColor $Couleur
}

function Ensure-OU {
    param([string]$Name, [string]$Path)
    $Dn = "OU=$Name,$Path"
    try {
        if (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$Dn'") {
            Log 'EXISTE' "OU $Dn"
        } else {
            New-ADOrganizationalUnit -Name $Name -Path $Path -ErrorAction Stop
            Log 'CREE' "OU $Dn"
        }
    } catch { Log 'ERREUR' "OU $Dn : $($_.Exception.Message)" }
}

function Ensure-Group {
    param([string]$Name, [string]$Path)
    try {
        if (Get-ADGroup -Filter "SamAccountName -eq '$Name'") {
            Log 'EXISTE' "Groupe $Name"
        } else {
            New-ADGroup -Name $Name -SamAccountName $Name -GroupScope Global `
                 -GroupCategory Security -Path $Path -ErrorAction Stop
            Log 'CREE' "Groupe $Name"
        }
    } catch { Log 'ERREUR' "Groupe $Name : $($_.Exception.Message)" }
}

function Ensure-User {
    param([string]$Prenom, [string]$Nom, [string]$Service)
    $Sam     = ("{0}.{1}" -f $Prenom, $Nom).ToLower()
    $Path    = "OU=$Service,OU=Utilisateurs,$BaseDN"
    $Groupe = "GG_$Service"
    try {
        if (Get-ADUser -Filter "SamAccountName -eq '$Sam'") {
            Log 'EXISTE' "Compte $Sam"
        } else {
            New-ADUser -Name "$Prenom $Nom" -GivenName $Prenom -Surname $Nom `
                 -DisplayName "$Prenom $Nom" -SamAccountName $Sam `
                 -UserPrincipalName "$Sam@$DnsRoot" -Path $Path `
                 -AccountPassword $Password -Enabled $true -ErrorAction Stop
            Log 'CREE' "Compte $Sam dans $Path"
        }
        $Membres = Get-ADGroupMember -Identity $Groupe -ErrorAction Stop |
             Select-Object -ExpandProperty SamAccountName
        if ($Membres -contains $Sam) {
            Log 'EXISTE' "$Sam deja membre de $Groupe"
        } else {
            Add-ADGroupMember -Identity $Groupe -Members $Sam -ErrorAction Stop
            Log 'CREE' "$Sam ajoute a $Groupe"
        }
    } catch { Log 'ERREUR' "Compte $Sam : $($_.Exception.Message)" }
}

#                                Programme
if (-not (Test-Path $CsvPath)) {
    Write-Host "CSV introuvable : $CsvPath" -ForegroundColor Red
    return
}
$Donnees = Import-Csv -Path $CsvPath -Delimiter ';'
$Services = $Donnees | ForEach-Object { $_.Service.Trim() } | Sort-Object -Unique

$Password = Read-Host "Mot de passe initial des comptes" -AsSecureString

Write-Host "`n--- Unites d'organisation ---"
foreach ($Racine in 'Utilisateurs', 'Postes', 'Groupes', 'Serveurs') {
    Ensure-OU $Racine $BaseDN
}
foreach ($S in $Services) {
    Ensure-OU $S "OU=Utilisateurs,$BaseDN"
    Ensure-OU $S "OU=Postes,$BaseDN"
}

Write-Host "`n--- Groupes ---"
foreach ($S in $Services) { Ensure-Group "GG_$S" "OU=Groupes,$BaseDN" }

Write-Host "`n--- Comptes ---"
foreach ($L in $Donnees) {
    Ensure-User $L.Prenom.Trim() $L.Nom.Trim() $L.Service.Trim()
}

Write-Host ("`nBilan : {0} cree(s), {1} deja present(s), {2} erreur(s)" -f `
     $Stats.CREE, $Stats.EXISTE, $Stats.ERREUR)
