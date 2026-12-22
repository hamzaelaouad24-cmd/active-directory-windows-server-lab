# ETAPE 2 : Serveur de fichiers, droits AGDLP, LAPS et sauvegarde

![Étape](https://img.shields.io/badge/%C3%89tape-2%20Administrer-2ec4b6)
![Server Core](https://img.shields.io/badge/Windows%20Server-Server%20Core-0078D4?logo=windows&logoColor=white)
![AGDLP](https://img.shields.io/badge/Mod%C3%A8le-AGDLP-1f5fa8)
![LAPS](https://img.shields.io/badge/LAPS-mots%20de%20passe%20locaux-d98e04)
![wbadmin](https://img.shields.io/badge/Sauvegarde-%C3%A9tat%20du%20syst%C3%A8me-607078)

Après le socle du TP1, on **administre** le domaine : un serveur de fichiers en **Server Core**, des droits organisés selon le modèle **AGDLP**, la compréhension de **Kerberos contre NTLM**, la gestion des mots de passe administrateur locaux avec **LAPS**, la **séparation des comptes d'administration** et la **sauvegarde de l'état du système** du contrôleur de domaine.

[← Retour à la vue d'ensemble](../README.md) · [← TP1](../tp1-annuaire-dns-kerberos-gpo/) · [TP3 →](../tp3-durcissement-audit-kerberoasting/)

## Sommaire

1. [Environnement](#environnement)
2. [Modèle AGDLP et partage](#1-modèle-agdlp-et-partage)
3. [Tests avec de vraies sessions](#2-tests-avec-de-vraies-sessions)
4. [Partage et NTFS : l'intersection](#3-partage-et-ntfs--lintersection)
5. [Jeton d'accès : le cas du nouvel arrivant](#4-jeton-daccès--le-cas-du-nouvel-arrivant)
6. [Kerberos contre NTLM](#5-kerberos-contre-ntlm)
7. [LAPS](#6-laps)
8. [Séparation des comptes d'administration](#7-séparation-des-comptes-dadministration)
9. [Sauvegarde de l'état du système](#8-sauvegarde-de-létat-du-système)
10. [Ce que j'en retiens](#ce-que-jen-retiens)

---

## Environnement

| Machine | Système | Adresse | Rôle |
|---|---|---|---|
| DC1-HAMZA | Windows Server 2025 (Desktop Experience) | 10.20.30.10/24 | Contrôleur de domaine |
| FS01-HAMZA | Windows Server 2025 **Server Core** | 10.20.30.20/24 | Serveur de fichiers |
| CLT1-HAMZA | Windows 11 | 10.20.30.50/24 | Poste du domaine |

Le serveur de fichiers est installé en **Server Core** (sans interface graphique) : surface d'attaque réduite, administration en PowerShell, comme dans un environnement d'entreprise.

---

## 1. Modèle AGDLP et partage

**AGDLP** : les **A**ccounts sont placés dans des **G**roupes **G**lobaux, eux-mêmes membres de groupes **D**omain **L**ocal, auxquels on attribue les **P**ermissions. Résultat : on ne gère jamais des droits compte par compte.

| Groupe global | Groupe de domaine local | Droit |
|---|---|---|
| GG_Finance | DL_RW_Factures | Modification |
| GG_Direction | DL_R_Factures | Lecture seule |

Le dossier `C:\Partages\Factures` est partagé sous le nom `Factures` : droits de partage **Change** (modification) pour `DL_RW_Factures` et **Read** pour `DL_R_Factures`, droits NTFS **Modify** et **Read & Execute** pour les mêmes groupes. Le groupe `Utilisateurs` est retiré des droits NTFS (`icacls … /remove`), de sorte que **personne d'autre** n'ait accès.

![Création des groupes DL et appartenances](screenshots/01_modele_agdlp_groupes.png)

![Droits de partage et ACL NTFS](screenshots/02_partage_et_acl_ntfs.png)

---

## 2. Tests avec de vraies sessions

Les droits sont vérifiés avec de **vraies sessions utilisateur** sur le poste (jamais avec le compte administrateur, qui fausserait le résultat). Avant chaque test : `klist purge` et `net use * /delete /y` pour repartir sans ticket ni connexion en mémoire.

| Compte | Service | Résultat attendu | Résultat constaté |
|---|---|---|---|
| jean.martin | Finance | Lecture et écriture | Conforme |
| chloe.bernard | Direction | Lecture seule | Lecture OK, création, modification et suppression refusées |
| emma.petit | Commercial | Aucun accès | Accès refusé |

![chloe.bernard : lecture seulement](screenshots/03_test_chloe_lecture_seule.png)

![emma.petit : accès refusé](screenshots/04_test_emma_acces_refuse.png)

---

## 3. Partage et NTFS : l'intersection

À la première version du partage, `DL_RW_Factures` n'avait que **Read** côté partage alors que le NTFS lui accordait **Modify** : le droit effectif était donc la **lecture seule**. Les droits de partage et NTFS se combinent par **intersection** : c'est le plus restrictif qui s'applique. Correction :

```powershell
Revoke-SmbShareAccess -Name Factures -AccountName "CORP\DL_RW_Factures" -Force
Grant-SmbShareAccess  -Name Factures -AccountName "CORP\DL_RW_Factures" -AccessRight Change -Force
```

![Partage Read contre NTFS Modify, puis correction](screenshots/05_partage_read_vs_ntfs_modify.png)

---

## 4. Jeton d'accès : le cas du nouvel arrivant

Scénario : **hugo.lambert**, nouveau comptable, est ajouté à `GG_Finance` alors que sa session est déjà ouverte. Constat : son **jeton d'accès** (construit à l'ouverture de session) ne contient pas le nouveau groupe, donc il n'a pas accès. Deux méthodes pour régler :

| Méthode | Effet |
|---|---|
| A. `klist purge` | Renouvelle les tickets Kerberos mais **ne change pas le jeton** |
| B. Fermer puis rouvrir la session | **Nouveau jeton**, accès accordé |

![Jeton de hugo.lambert sans les groupes](screenshots/06_hugo_jeton_sans_groupes.png)

![Après nouvelle session : tickets et accès au partage](screenshots/07_hugo_nouveau_jeton_acces_ok.png)

---

## 5. Kerberos contre NTLM

Accéder au partage **par son nom** utilise Kerberos (ticket `cifs/FS01-HAMZA`). Accéder **par l'adresse IP** force NTLM. Pour le prouver, une GPO d'**audit NTLM** (`GPO Audit-NTLM-Serveurs`) est appliquée sur le serveur de fichiers : l'événement **4022** (journal `Microsoft-Windows-NTLM/Operational`) enregistre alors l'utilisation de NTLM, avec le client et le service visé.

```powershell
Get-WinEvent -LogName "Microsoft-Windows-NTLM/Operational" -MaxEvents 5 | Format-List TimeCreated, Id, Message
```

La session SMB utilise le dialecte **3.1.1**. La **signature** SMB n'est pas exigée et le **chiffrement** SMB est désactivé par défaut (`False`) : des durcissements possibles, que je n'ai pas activés ici.

![Événement 4022 : NTLM utilisé par jean.martin depuis CLT1](screenshots/08_ntlm_evenement_4022.png)

![Dialecte SMB 3.1.1, signature et chiffrement](screenshots/09_smb_dialecte_signature.png)

---

## 6. LAPS

**LAPS** gère automatiquement le mot de passe du **compte administrateur local** de chaque poste : unique, aléatoire, changé régulièrement, **stocké chiffré dans l'annuaire**. On évite ainsi un même mot de passe d'administrateur local partout (mouvement latéral).

Mise en place : extension du schéma, droits de l'ordinateur et du groupe de lecture, GPO `LAPS-Postes` (sauvegarde dans Active Directory, mot de passe chiffré). Seuls les membres de `GG_LAPS_Lecture` peuvent **déchiffrer** : un compte non autorisé voit `DecryptionStatus : Unauthorized` et un mot de passe vide.

```powershell
Get-LapsADPassword -Identity "CLT1-HAMZA" -AsPlainText
```

![Déchiffrement refusé : Unauthorized](screenshots/10_laps_dechiffrement_non_autorise.png)

> Les captures montrant le mot de passe LAPS déchiffré ne sont volontairement pas publiées.

---

## 7. Séparation des comptes d'administration

Un administrateur ne doit pas travailler avec un compte à hauts privilèges au quotidien. J'ai séparé :

- `david.robert` : compte de travail, sans privilège ;
- `adm-david.robert` : compte d'administration (membre des groupes d'administration).

Une GPO **Interdire-Admins-Postes**, liée à l'OU des postes, interdit aux administrateurs du domaine d'ouvrir une session sur les **postes de travail** (`Deny log on locally` et `Deny log on through Remote Desktop`). L'objectif : si un poste est compromis, les identifiants d'un administrateur de domaine ne s'y trouvent pas.

![Ouverture de session d'un administrateur refusée sur le poste](screenshots/11_interdiction_connexion_admin.png)

---

## 8. Sauvegarde de l'état du système

Sur le contrôleur de domaine : ajout de la fonctionnalité **Windows Server Backup**, d'un second disque virtuel, puis sauvegarde de l'**état du système** (annuaire, SYSVOL, registre…) avec `wbadmin`. Un **instantané de VM** dépend du même stockage et ne remplace pas une vraie sauvegarde.

```powershell
wbadmin get versions
```

![Sauvegarde de l'état du système terminée](screenshots/12_sauvegarde_etat_systeme_ok.png)

![Version disponible sur le disque de sauvegarde](screenshots/13_wbadmin_get_versions.png)

---

## Ce que j'en retiens

- **AGDLP** : on gère des groupes, jamais des droits individuels.
- Les droits de **partage** et de **NTFS** se combinent par **intersection**.
- Le **jeton d'accès** est figé à l'ouverture de session : `klist purge` ne suffit pas.
- Sans le **nom**, Kerberos n'est pas utilisé : l'accès par IP passe par **NTLM**, que l'on peut auditer.
- **LAPS** supprime le mot de passe administrateur local partagé entre postes.
- Un administrateur a **deux comptes** : un pour travailler, un pour administrer.
- Une **sauvegarde de l'état du système** doit exister avant d'en avoir besoin.

**Suite :** [TP3, durcissement, audit et Kerberoasting](../tp3-durcissement-audit-kerberoasting/)
