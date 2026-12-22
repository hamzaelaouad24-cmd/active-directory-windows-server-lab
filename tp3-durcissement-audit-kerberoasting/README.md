# ETAPE 3: Durcissement, audit, Protected Users et Kerberoasting

![Étape](https://img.shields.io/badge/%C3%89tape-3%20S%C3%A9curiser-ffb703)
![Audit](https://img.shields.io/badge/Audit-%C3%A9v%C3%A9nements%20Windows-1f5fa8)
![Protected Users](https://img.shields.io/badge/Protected%20Users-durcissement-8a2be2)
![Kerberoasting](https://img.shields.io/badge/Kerberoasting-d%C3%A9tection%20et%20rem%C3%A9diation-c1121f)
![Corbeille AD](https://img.shields.io/badge/Corbeille%20AD-restauration-2a9d8f)

Troisième étape : on **sécurise** le domaine construit aux TP1 et TP2. Politique de mots de passe, journalisation des événements utiles, **résolution d'un incident réel de verrouillage de compte** à partir des journaux, groupe **Protected Users**, repérage d'une exposition au **Kerberoasting** (côté défense) et **restauration d'un objet supprimé** avec la corbeille Active Directory.

[← Retour à la vue d'ensemble](../README.md) · [← TP2](../tp2-fichiers-agdlp-laps-sauvegarde/)

## Sommaire

1. [Environnement](#environnement)
2. [Politique de mots de passe et verrouillage](#1-politique-de-mots-de-passe-et-verrouillage)
3. [Audit des événements](#2-audit-des-événements)
4. [Incident : un compte qui se verrouille en boucle](#3-incident--un-compte-qui-se-verrouille-en-boucle)
5. [Protected Users](#4-protected-users)
6. [Exposition au Kerberoasting](#5-exposition-au-kerberoasting)
7. [Corbeille Active Directory](#6-corbeille-active-directory)
8. [Anomalies rencontrées](#anomalies-rencontrées)
9. [Ce que j'en retiens](#ce-que-jen-retiens)

---

## Environnement

Même labo qu'au TP2 : DC1-HAMZA (10.20.30.10), FS01-HAMZA en Server Core (10.20.30.20), CLT1-HAMZA (10.20.30.50), domaine `corp.example.com`. Comptes ajoutés pour ce TP : `hugo.lambert` (Finance, compte de la tâche planifiée), `svc-rapport` (compte de service avec SPN, OU `Comptes_Service`), `restore.test` (compte jetable pour la corbeille).

---

## 1. Politique de mots de passe et verrouillage

La politique du domaine passe de 7 caractères sans verrouillage à **12 caractères, complexité activée, verrouillage après 5 échecs pendant 15 minutes**.

```powershell
Set-ADDefaultDomainPasswordPolicy -Identity corp.example.com `
    -MinPasswordLength 12 -ComplexityEnabled $true `
    -LockoutThreshold 5 -LockoutDuration 00:15:00 -LockoutObservationWindow 00:15:00
gpupdate /force
net accounts /domain
```

![Politique de mots de passe du domaine](screenshots/01_politique_mdp_domaine.png)

**Une GPO ne change pas la politique de mots de passe des comptes du domaine.** J'ai créé une GPO de 16 caractères liée à l'OU des postes Finance, puis constaté qu'elle ne s'appliquait pas aux comptes du domaine : la politique des comptes du domaine est définie **au niveau du domaine**. Une GPO liée à une OU n'agit que sur les comptes locaux des postes concernés. J'ai donc supprimé le lien.

Pour imposer une règle plus stricte à certains comptes, on utilise une **PSO** (*Password Settings Object*) appliquée à un groupe :

| Réglage | Domaine | `PSO_Admins` |
|---|---|---|
| Longueur minimale | 12 | **16** |
| Verrouillage | 5 échecs, 15 min | 5 échecs, **30 min** |
| Âge maximal | 42 jours | 180 jours |
| Historique | 24 | 24 |
| Appliquée à | tous | groupe `GG_PSO_Admins` |

`Get-ADUserResultantPasswordPolicy` confirme que la PSO s'applique à `adm-david.robert`.

![PSO effective pour adm-david.robert](screenshots/02_pso_admins_effective.png)

> Les captures qui montraient des mots de passe saisis dans des commandes ne sont volontairement pas publiées.

---

## 2. Audit des événements

Une GPO `GPO_DC_AUDIT`, liée à l'OU `Domain Controllers`, active la journalisation de ce qui compte pour la détection :

- **Connexion de compte** : service d'authentification Kerberos et opérations de ticket de service (succès et échec) ;
- **Gestion des comptes** : groupes de sécurité et comptes d'utilisateur ;
- **Ouverture et fermeture de session** : succès et échec.

```powershell
auditpol /get /category:*
```

![Stratégie d'audit effective](screenshots/03_auditpol_kerberos_comptes.png)

Événements exploités :

| ID | Signification | Usage |
|---|---|---|
| 4740 | Compte verrouillé | Trouver **quel ordinateur** provoque le verrouillage |
| 4771 | Échec de pré-authentification Kerberos | Voir les mauvais mots de passe |
| 4728 | Membre ajouté à un groupe global de sécurité | **Ajout aux Admins du domaine** |
| 4624 | Ouverture de session réussie | Lier une session à l'action suivante |
| 4769 | Demande de ticket de service Kerberos | Type de chiffrement d'un ticket (Kerberoasting) |

![4740 : compte verrouillé et ordinateur appelant](screenshots/04_evenement_4740_verrouillage.png)

![4728 : ajout d'un compte aux Admins du domaine, avec l'auteur](screenshots/05_evenement_4728_ajout_admins_domaine.png)

![4624 : session de l'auteur, identifiant de session lié](screenshots/06_evenement_4624_session_liee.png)

---

## 3. Incident : un compte qui se verrouille en boucle

**Symptôme** : l'utilisateur affirme ne jamais se tromper de mot de passe, et pourtant le compte `hugo.lambert` se verrouille plusieurs fois par jour ; un déverrouillage ne règle le problème que pour quelques minutes.

**Démarche** (du contrôleur de domaine vers la source) :

1. **DC1, événement 4740** : le compte est verrouillé après 5 échecs, et l'ordinateur appelant est **FS01**, pas le poste de Hugo. Il se reverrouille ensuite tout seul chaque fois que les 15 minutes de verrouillage expirent (trois 4740 relevés sans aucune action de l'utilisateur).
2. **DC1, événement 4771** : les échecs de pré-authentification Kerberos viennent tous de `10.20.30.20` (FS01) et tombent **une fois par minute, à la seconde près** : ce n'est pas un humain, c'est un processus automatique.
3. **FS01, événement 4625** : type d'ouverture de session 4 (**batch**), celui d'une tâche planifiée, avec le sous-état « mot de passe incorrect ». Une seule tâche tourne sous ce compte : `Rapport_Factures`, qui a enregistré son mot de passe **avant** les réinitialisations. Le Planificateur journalise aussi les événements 101 et 104.
4. **Correction** : déverrouiller le compte, mettre à jour les identifiants de la tâche, puis constater `LastTaskResult 0` et l'absence de nouveau verrouillage.

![Hugo verrouillé à nouveau (4740, plusieurs fois)](screenshots/07_hugo_reverrouillage_4740.png)

![Journal du Planificateur de tâches sur FS01 : échec pour Rapport_Factures](screenshots/08_planificateur_taches_erreur.png)

![Tâche corrigée : LastTaskResult 0](screenshots/09_tache_corrigee_resultat_0.png)

**Leçon** : un verrouillage « mystérieux » vient souvent d'un **mot de passe obsolète mémorisé** (tâche, service, lecteur réseau). Un compte de service dont le mot de passe est géré automatiquement serait une meilleure pratique.

---

## 4. Protected Users

`Protected Users` est un groupe qui retire les faiblesses exploitées pour **voler ou rejouer des identifiants**. Mesure sur `adm-david.robert` :

| | Avant | Après (Protected Users) |
|---|---|---|
| Durée de vie du TGT | 10 h | **4 h**, sans renouvellement (`RenewUntil` = `EndTime`) |
| Chiffrement du ticket | AES-256 | AES-256 uniquement (plus de RC4) |
| NTLM | possible | **refusé** |
| Délégation | possible | interdite |

```powershell
Add-ADGroupMember -Identity "Protected Users" -Members adm-david.robert
klist tgt
dir \\10.20.30.20\C$      # par IP : plus de NTLM possible, donc refusé
```

![TGT de 4 h après ajout à Protected Users](screenshots/10_protected_users_tgt_aes256.png)

![Accès par IP refusé : NTLM n'est plus possible](screenshots/11_protected_users_acces_ip_refuse.png)

**Pourquoi ne pas y mettre tous les comptes ?** Les restrictions (pas de NTLM, TGT de 4 h, pas de délégation) peuvent casser des applications et des comptes de service. On le réserve aux **comptes à privilèges**, après avoir vérifié qu'un accès d'urgence existe. À la fin du TP, le compte a été **retiré** du groupe.

---

## 5. Exposition au Kerberoasting

**Principe (côté défense)** : tout utilisateur du domaine peut demander un ticket de service pour un compte qui possède un **SPN**. Ce ticket est chiffré avec la clé dérivée du mot de passe du compte de service : s'il est chiffré en **RC4** et que le mot de passe est faible, il peut être cassé **hors ligne**.

**Constat** : le compte `svc-rapport` (SPN `HTTP/rapport.corp.example.com`, mot de passe sans expiration) délivre un ticket **RC4** (type `0x17` dans l'événement 4769).

**Remédiation** : forcer le chiffrement **AES** pour ce compte et renouveler son mot de passe : le ticket devient **AES-256** (`0x12`).

```powershell
klist                                                     # ticket de service : RC4-HMAC(NT)
Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4769} -MaxEvents 30
```

![Ticket de service chiffré en RC4](screenshots/12_ticket_service_rc4.png)

![Après remédiation : type de chiffrement 0x12 (AES-256)](screenshots/13_ticket_service_aes_0x12.png)

> **Le compte n'est pas pour autant « à l'abri »** : passer en AES ralentit une attaque hors ligne, mais un mot de passe faible reste vulnérable. La mesure durable est un **mot de passe long et aléatoire** ou un compte de service à mot de passe géré automatiquement.

---

## 6. Corbeille Active Directory

- **Protection contre la suppression accidentelle** : les OU de l'annuaire sont protégées ; une suppression d'essai est refusée tant que la protection est active.
- **Corbeille AD** : fonctionnalité optionnelle, activée au niveau de la forêt (**irréversible**). Un objet supprimé est conservé avec ses attributs et peut être restauré.
- **Test** : suppression puis restauration du compte `restore.test`, qui retrouve son emplacement et son appartenance à `GG_Finance`.

```powershell
Get-ADGroupMember -Identity "GG_Finance" | Where-Object SamAccountName -eq "restore.test" | Select-Object Name, SamAccountName
```

![Compte restauré, de nouveau membre de GG_Finance](screenshots/14_restauration_corbeille_ad.png)

La corbeille ne remplace pas la **sauvegarde de l'état du système** du TP2 : elle protège contre la suppression d'objets, pas contre la perte du contrôleur de domaine.

---

## Anomalies rencontrées

| N° | Anomalie | Statut |
|---|---|---|
| INC-01 | L'éditeur de GPO refuse 16 caractères | Contournée |
| INC-02 | Mot de passe d'`adm-david.robert` oublié | Résolue |
| INC-03 | La tâche `Rapport_Factures` ne démarre pas (267011 puis `0x80070569`) | Résolue |
| INC-04 | Console bloquée, service Planificateur impossible à redémarrer | Résolue |
| INC-05 | `LastTaskResult 1` : FS01 ne joint pas NETLOGON, DC1 était éteint | Résolue |
| INC-06 | Premier relevé trop tôt : le compte n'était pas encore verrouillé | Résolue |
| INC-07 | Correction refusée tant que le compte est verrouillé | Résolue |
| INC-08 | `klist purge` supprime aussi le TGT | Résolue |
| INC-09 | `klist` n'affiche aucun ticket | Résolue |
| INC-10 | Captures prises dans la mauvaise session | Résolue |
| INC-11 | Le retrait de Protected Users n'a pas abouti du premier coup | Résolue |
| INC-12 | OU `Domain Controllers` non protégée contre la suppression | **À corriger** |
| INC-13 | OU `ENTREPRISE` absente pour la partie 5 | Contournée |
| INC-14 | Vérification lancée avant la restauration | Résolue |

---

## Ce que j'en retiens

- La politique de mots de passe d'un domaine se définit **au niveau du domaine** ou par **PSO**, pas par une GPO d'OU.
- L'**audit** n'est utile que s'il est configuré **avant** l'incident, et que l'on sait lire les événements 4740, 4771, 4624, 4728 et 4769.
- Un verrouillage répété se remonte du **DC vers le poste source** : 4740, puis 4771, puis la tâche ou le service fautif.
- `klist purge` supprime aussi le **TGT** : attention aux manipulations pendant un diagnostic.
- **Protected Users** durcit fortement, mais se **réserve aux comptes à privilèges** et se teste avec un accès de secours.
- Le Kerberoasting n'est pas « corrigé » par AES : seul un **mot de passe robuste** (ou un compte géré) règle le fond du problème.
- La corbeille AD protège contre l'erreur d'objet, **pas contre la perte du contrôleur**.
