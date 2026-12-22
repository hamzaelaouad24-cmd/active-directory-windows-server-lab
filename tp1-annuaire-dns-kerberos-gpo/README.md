# ETAPE 1 : Annuaire, DNS, Kerberos et GPO

![Étape](https://img.shields.io/badge/%C3%89tape-1%20Construire-3aa0ff)
![AD DS](https://img.shields.io/badge/AD%20DS-DNS-1f5fa8)
![Kerberos](https://img.shields.io/badge/Kerberos-klist-8a2be2)
![GPO](https://img.shields.io/badge/GPO-gpresult-2a9d8f)
![PowerShell](https://img.shields.io/badge/PowerShell-5391FE?logo=powershell&logoColor=white)

Construction du socle du laboratoire : un contrôleur de domaine, un annuaire peuplé par script, un poste Windows 11 joint au domaine, puis observation du fonctionnement de Kerberos et des GPO. Une **panne DNS** est provoquée et diagnostiquée en fin de l'ètape.

[← Retour à la vue d'ensemble](../README.md)

## Sommaire

1. [Environnement](#environnement)
2. [Déploiement du contrôleur de domaine](#1-déploiement-du-contrôleur-de-domaine)
3. [Annuaire créé par script](#2-annuaire-créé-par-script)
4. [Poste joint au domaine](#3-poste-joint-au-domaine)
5. [Kerberos et jeton d'accès](#4-kerberos-et-jeton-daccès)
6. [Stratégies de groupe (GPO)](#5-stratégies-de-groupe-gpo)
7. [Panne DNS et diagnostic](#6-panne-dns-et-diagnostic)
8. [Anomalies rencontrées](#anomalies-rencontrées)
9. [Ce que j'en retiens](#ce-que-jen-retiens)

---

## Environnement

| Machine | Système | Adresse | Rôle |
|---|---|---|---|
| DC1-HAMZA | Windows Server 2025 (Desktop Experience) | 10.20.30.10/24 | Contrôleur de domaine, DNS |
| CLT1-HAMZA | Windows 11 | 10.20.30.20/24 | Poste du domaine |

Domaine `corp.example.com`, réseau isolé `10.20.30.0/24`, VMware Workstation.

---

## 1. Déploiement du contrôleur de domaine

J'ai installé le rôle AD DS (avec le DNS), promu le serveur en contrôleur d'une nouvelle forêt `corp.example.com`, puis vérifié que tout était en place : rôles visibles dans le Gestionnaire de serveur, **zones DNS** créées par la promotion, **enregistrements SRV** qui permettent aux postes de trouver le contrôleur, partages `SYSVOL` et `NETLOGON`.

![Gestionnaire de serveur après promotion](screenshots/01_server_manager_adds_dns.png)

Le DNS publie l'enregistrement qui permet de localiser le contrôleur de domaine :

```powershell
nslookup -type=SRV _ldap._tcp.dc._msdcs.corp.example.com
```

![Zones DNS et enregistrement SRV](screenshots/02_zones_dns_et_srv.png)

![SYSVOL et NETLOGON](screenshots/03_sysvol_netlogon.png)

> Les messages « DNS request timed out » de `nslookup` sur `::1` sont normaux : il n'y a pas de zone inverse pour cette adresse. La réponse arrive ensuite correctement (anomalie INC-09, classée « normal »).

---

## 2. Annuaire créé par script

L'annuaire est créé par un **script PowerShell idempotent**, [`scripts/Creer-Annuaire.ps1`](scripts/Creer-Annuaire.ps1), à partir d'un fichier CSV (prénom, nom, service). Idempotent signifie qu'on peut le relancer sans créer de doublon ni d'erreur.

Ce que fait le script :

- crée l'arborescence d'**OU** (`Utilisateurs`, `Postes`, `Groupes`, `Serveurs`, avec un sous-niveau par service) ;
- crée les **groupes globaux** `GG_Commercial`, `GG_Direction`, `GG_Finance`, `GG_Informatique` ;
- crée les **comptes** dans la bonne OU et les ajoute au groupe de leur service ;
- demande le mot de passe initial en **saisie sécurisée** (`Read-Host -AsSecureString`) : **aucun mot de passe n'est écrit dans le code** ;
- affiche pour chaque objet `[CREE]` ou `[EXISTE]`, puis un bilan.

| Exécution | Résultat |
|---|---|
| 1re | 36 créés, 0 déjà présent, 0 erreur |
| 2e | 0 créé, 36 déjà présents, 0 erreur |

![Première exécution : 36 objets créés](screenshots/04_script_36_objets_crees.png)

![Seconde exécution : 36 objets déjà présents](screenshots/05_script_idempotent_36_existants.png)

Vérification d'un compte (emplacement, identifiant de sécurité, groupe) :

```powershell
Get-ADUser jean.martin | Select-Object Name, SamAccountName, DistinguishedName, SID | Format-List
Get-ADPrincipalGroupMembership -Identity jean.martin | Select-Object Name
```

![Compte jean.martin : DN, SID et groupe GG_Finance](screenshots/06_jean_martin_dn_sid_groupe.png)

> Le fichier CSV de population fourni par l'enseignant n'est pas publié dans ce dépôt.

---

## 3. Poste joint au domaine

Après avoir pointé le DNS du poste vers le contrôleur et joint CLT1 au domaine, j'ai vérifié que le poste trouve bien son contrôleur et ouvre ses sessions auprès de lui :

```powershell
nltest /dsgetdc:corp.example.com
echo $env:LOGONSERVER
```

![Le poste localise le contrôleur de domaine](screenshots/07_nltest_srv_logonserver.png)

---

## 4. Kerberos et jeton d'accès

Deux constats importants, prouvés par la manipulation.

**Le jeton d'accès est construit à l'ouverture de session.** J'ai ajouté le compte de Jean à un groupe supplémentaire : il n'apparaît dans `whoami /groups` qu'après une **nouvelle ouverture de session**.

![Jeton après réouverture de session](screenshots/08_jeton_apres_reouverture_session.png)

**Kerberos dépend du nom, pas de l'adresse IP.** Après un accès par nom au contrôleur, `klist` montre le TGT (`krbtgt`) et les tickets de service (`cifs`, `ldap`) en AES-256. En passant par l'adresse IP, aucun ticket Kerberos n'est obtenu.

```powershell
klist
net use \\10.20.30.10\NETLOGON
```

![TGT et tickets de service dans le cache](screenshots/09_klist_tgt_et_ticket_cifs.png)

![Accès par l'IP : pas de Kerberos](screenshots/10_acces_par_ip_sans_kerberos.png)

> Dans mon labo, l'accès par l'adresse IP a été rejeté. J'ai constaté l'absence de ticket Kerberos, mais **je n'ai pas pu établir la cause exacte du rejet** (anomalie INC-11, « non élucidé »).

---

## 5. Stratégies de groupe (GPO)

Mise en évidence de l'ordre d'application **local, site, domaine, OU** (LSDOU) avec une même valeur définie à deux niveaux : verrouillage de session après **600 s** (GPO du domaine) puis **300 s** (GPO liée à l'OU des postes Finance), contrôlée dans le registre :

```powershell
gpresult /r /scope computer
Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name InactivityTimeoutSecs
```

Quand j'ai retiré « Utilisateurs authentifiés » du **filtrage de sécurité** de la GPO Finance, elle a cessé de s'appliquer (la valeur retombe à 600 s) : une GPO de configuration *ordinateur* doit être lisible par le **compte de l'ordinateur**. Le droit rétabli, la valeur redevient 300 s.

![GPO Finance listée comme refusée, valeur à 600](screenshots/11_gpo_finance_non_appliquee.png)

![GPO Finance appliquée, valeur à 300](screenshots/12_gpo_finance_corrigee.png)

---

## 6. Panne DNS et diagnostic

Scénario : le DNS du poste est remplacé par `8.8.8.8` (hors du labo).

1. **Symptôme** : le poste ne trouve plus le contrôleur (`nslookup` sans réponse, `nltest` en erreur `ERROR_NO_SUCH_DOMAIN`), alors que le réseau fonctionne (`Test-NetConnection 10.20.30.10 -Port 445` réussit).
2. **Constat piégeur** : l'utilisateur peut quand même ouvrir une session, grâce aux **identifiants mis en cache**.
3. **Correction** :

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet0" -ServerAddresses 10.20.30.10
Clear-DnsClientCache
gpupdate /force
```

![Diagnostic : le port 445 répond mais le DNS ne résout pas](screenshots/13_panne_dns_diagnostic.png)

![Correction et quatre preuves de retour à la normale](screenshots/14_panne_dns_correction_4_preuves.png)

---

## Anomalies rencontrées

Chaque anomalie est documentée (symptôme, hypothèse, preuve, correction) dans le compte rendu ; voici le résumé. Les anomalies sans explication certaine sont marquées comme telles.

| N° | Anomalie | Statut |
|---|---|---|
| INC-01 | CLT1 ne démarre pas sur l'ISO (« EFI Network, Time out ») | Résolue |
| INC-02 | Windows 11 refuse l'installation (RAM insuffisante) | Résolue |
| INC-03 | L'installation de Windows 11 exige une connexion Internet | Résolue |
| INC-04 | Nom Windows de DC1 aléatoire | Résolue |
| INC-05 | Échec de l'installation du rôle AD DS | Résolue |
| INC-06 | Clavier QWERTY dans la VM et nom du compte intégré | Résolue |
| INC-07 | Promotion refusée par la vérification des prérequis | Résolue |
| INC-08 | Copier-coller indisponible sur CLT1 | Traitée |
| INC-09 | Messages « DNS request timed out » de `nslookup` | Normal |
| INC-10 | Coupure réseau CLT1 vers DC1 (cause non établie) | **Non élucidée** |
| INC-11 | Accès par l'IP au partage : cause du rejet non établie | **Non élucidée** |
| INC-12 | `LOGONSERVER` = `\\DC1-HAMZA` pendant la panne DNS | **Non élucidée** |
| INC-13 | Changement de DNS refusé (`PermissionDenied`) | Résolue |

---

## Ce que j'en retiens

- Le **DNS est indispensable** à Active Directory : une panne de résolution est invisible tant qu'une session en cache existe.
- Un script d'annuaire doit être **idempotent** et ne **jamais contenir de mot de passe**.
- **Le jeton d'accès** ne change qu'à une nouvelle session.
- **Kerberos** s'appuie sur des noms de service ; l'adresse IP contourne ce mécanisme.
- Une GPO bien liée peut **ne pas s'appliquer** à cause de son filtrage de sécurité.
- Il vaut mieux **noter une cause non établie** que d'inventer une explication.

**Suite :** [TP2, serveur de fichiers, droits, LAPS et sauvegarde](../tp2-fichiers-agdlp-laps-sauvegarde/)
