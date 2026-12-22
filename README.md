<p align="center">
  <img src="assets/banner.png" alt="Active Directory Windows Server Lab" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows%20Server-2025-0078D4?logo=windows&logoColor=white" alt="Windows Server 2025">
  <img src="https://img.shields.io/badge/Windows-11%20Pro-0078D4?logo=windows11&logoColor=white" alt="Windows 11">
  <img src="https://img.shields.io/badge/Active%20Directory-AD%20DS-1f5fa8" alt="Active Directory">
  <img src="https://img.shields.io/badge/PowerShell-5391FE?logo=powershell&logoColor=white" alt="PowerShell">
  <img src="https://img.shields.io/badge/Kerberos-authentification-8a2be2" alt="Kerberos">
  <img src="https://img.shields.io/badge/GPO-Group%20Policy-2a9d8f" alt="GPO">
  <img src="https://img.shields.io/badge/VMware-Workstation-607078?logo=vmware&logoColor=white" alt="VMware">
  <img src="https://img.shields.io/badge/License-MIT-yellow" alt="MIT">
</p>

# Active Directory Windows Server Lab

Mini-entreprise Active Directory construite de zéro dans un laboratoire isolé, puis administrée et durcie en trois étapes : **un contrôleur de domaine, un serveur de fichiers en Server Core et un poste Windows 11**. Chaque affirmation du dépôt s'appuie sur une commande et sur son résultat réel (captures d'écran à l'appui), y compris les pannes que j'ai rencontrées et diagnostiquées.

> Projets réalisés dans le cadre du module Windows Server de la formation **B2 Cybersécurité (ECE Paris, 2026/2027)**. Les trois TP partagent le même domaine et se complètent : **construire, administrer, sécuriser**.

---

## Sommaire

1. [Le labo en un coup d'œil](#le-labo-en-un-coup-dœil)
2. [Les trois étapes](#les-trois-étapes)
3. [Compétences démontrées](#compétences-démontrées)
4. [Résultats concrets](#résultats-concrets)
5. [Ma méthode de travail](#ma-méthode-de-travail)
6. [Ce que j'ai appris](#ce-que-jai-appris)
7. [Limites et honnêteté](#limites-et-honnêteté)
8. [Structure du dépôt](#structure-du-dépôt)

---

## Le labo en un coup d'œil

![Architecture du labo](assets/architecture.png)

| Machine | Système | Adresse | Rôle |
|---|---|---|---|
| **DC1-HAMZA** | Windows Server 2025 Standard (Desktop Experience) | 10.20.30.10/24 | Contrôleur de domaine, DNS, catalogue global |
| **FS01-HAMZA** | Windows Server 2025 (Server Core) | 10.20.30.20/24 | Serveur de fichiers (TP2 et TP3) |
| **CLT1-HAMZA** | Windows 11 Pro | 10.20.30.50/24 (10.20.30.20 au TP1) | Poste utilisateur du domaine |

- **Domaine** : `corp.example.com` (NetBIOS `CORP`), réseau isolé `10.20.30.0/24`, sans DHCP ni Internet.
- **Hyperviseur** : VMware Workstation (instantanés « Installation propre » pris après les installations).
- **Population** : 10 comptes répartis dans 4 services (Finance, Direction, Commercial, Informatique), plus des comptes d'administration séparés des comptes de travail.

---

## Les trois étapes

| | Étape | Thème | Ce qui est réalisé |
|---|---|---|---|
| **1** | [**Construire**](tp1-annuaire-dns-kerberos-gpo/) | Domaine, DNS, annuaire, authentification, GPO | Promotion du contrôleur de domaine, script d'annuaire idempotent, jonction du poste, observation de Kerberos, GPO en cascade, panne DNS diagnostiquée |
| **2** | [**Administrer**](tp2-fichiers-agdlp-laps-sauvegarde/) | Serveur de fichiers, droits, mots de passe locaux, sauvegarde | Modèle AGDLP, partage et NTFS, Kerberos contre NTLM, LAPS, séparation des comptes d'administration, sauvegarde de l'état système |
| **3** | [**Sécuriser**](tp3-durcissement-audit-kerberoasting/) | Durcissement, audit, détection, reprise | Politique de mots de passe et PSO, audit des événements, résolution d'un incident de verrouillage, Protected Users, exposition Kerberoasting, corbeille Active Directory |

---

## Compétences démontrées

| Domaine | Ce que j'ai mis en pratique |
|---|---|
| **Active Directory** | Promotion d'un DC, structure d'OU, comptes et groupes, rôles FSMO, SYSVOL et NETLOGON, corbeille AD |
| **DNS** | Zones intégrées à l'annuaire, enregistrements SRV, diagnostic d'une panne de résolution |
| **Authentification** | Kerberos (TGT, tickets de service, SPN), NTLM, jeton d'accès, mise en cache des identifiants |
| **GPO** | Ordre LSDOU, filtrage de sécurité, diagnostic avec `gpresult`, GPO d'audit, de LAPS et de restriction de connexion |
| **Serveur de fichiers** | Server Core, partage et permissions NTFS, modèle AGDLP, intersection partage/NTFS |
| **Sécurité Windows** | Politique de mots de passe, PSO, LAPS, Protected Users, séparation des comptes d'administration, exposition Kerberoasting |
| **Audit et détection** | `auditpol`, événements 4624, 4625, 4728, 4740, 4767, 4769, 4771, corrélation des journaux |
| **Résolution d'incidents** | Démarche hypothèse, preuve, correction, avec un journal d'anomalies par TP |
| **Sauvegarde** | Sauvegarde de l'état système d'un DC (`wbadmin`) |
| **PowerShell** | Script d'annuaire idempotent, nombreuses commandes d'administration et de diagnostic |
| **Documentation** | Comptes rendus détaillés, un journal d'anomalies pour chaque TP |

---

## Résultats concrets

- **Script d'annuaire idempotent** : à la première exécution 36 objets créés (12 OU, 4 groupes, 10 comptes, 10 appartenances), à la seconde 0 créé, 36 déjà présents, 0 erreur ([voir le script](tp1-annuaire-dns-kerberos-gpo/scripts/Creer-Annuaire.ps1)).
- **GPO diagnostiquée** : une GPO « Finance » qui cessait de s'appliquer, expliquée par le filtrage de sécurité (retrait d'« Utilisateurs authentifiés », donc plus de droit d'application pour le compte *ordinateur*), puis corrigée et prouvée.
- **Panne DNS résolue** : poste en DNS 8.8.8.8, session ouverte quand même grâce aux identifiants en cache (type de session 11), diagnostic par `nslookup`, `nltest` et `Test-NetConnection`, correction et quatre preuves de retour à la normale.
- **Droits « ni plus, ni moins »** : trois comptes de test (Finance, Direction, Commercial) dont les droits correspondent exactement au cahier des charges, testés avec de vraies sessions.
- **Incident de verrouillage** : un compte qui se verrouillait en boucle, retracé du contrôleur de domaine (événements 4740 et 4771) jusqu'à une tâche planifiée au mot de passe périmé sur le serveur de fichiers.
- **Kerberoasting (côté défense)** : un compte de service avec SPN dont le ticket était chiffré en RC4 (`0x17`), puis passé en AES-256 (`0x12`).
- **Restauration** : un compte supprimé restauré avec son emplacement et son appartenance à GG_Finance via la corbeille Active Directory.

---

## Ma méthode de travail

1. **Chaque affirmation a une preuve** : une commande, son résultat, une capture.
2. **Je teste avec de vraies sessions** utilisateur plutôt qu'avec l'administrateur, qui fausserait la démonstration.
3. **Je documente les pannes** : symptôme, hypothèse, preuve, correction. Les anomalies que je n'ai pas réussi à expliquer sont notées comme **non élucidées**, pas masquées.
4. **Je pars d'un état propre** : instantanés après installation, pour pouvoir revenir en arrière.

---

## Ce que j'ai appris

- Le **DNS est le socle d'Active Directory** : sans lui, le poste ne trouve pas son contrôleur, mais il peut sembler fonctionner (session en cache).
- Le **jeton d'accès est construit à l'ouverture de session** : un nouveau groupe n'apparaît qu'après une nouvelle session, et `klist purge` ne le change pas.
- **Kerberos dépend du nom**, pas de l'adresse IP : accéder à un partage par son IP repasse par NTLM (ou échoue).
- Les permissions d'un partage et celles du NTFS **se combinent par intersection** : la plus restrictive gagne.
- Une GPO peut être liée correctement et **ne pas s'appliquer** à cause du filtrage de sécurité.
- Une **tâche planifiée oubliée** peut verrouiller un compte en boucle : c'est l'audit qui permet de retrouver la source.
- La sécurité n'est pas binaire : un compte de service durci reste attaquable hors ligne si son mot de passe est faible.

---

## Limites et honnêteté

- Environnement de **laboratoire** : un seul contrôleur de domaine, réseau isolé, pas de réplication.
- Certaines anomalies du TP1 sont restées **non élucidées** (coupure réseau passagère, rejet de l'accès par IP, `LOGONSERVER` pendant la panne DNS) : elles sont décrites avec leurs preuves.
- Le groupe **Protected Users** a été testé puis retiré à la fin du TP ; il n'est pas déployé durablement.
- Aucun secret n'est publié. Les captures présentées ont été choisies et relues pour ne montrer **aucun mot de passe**. Le fichier CSV de population fourni par l'enseignant n'est pas inclus.

---

## Structure du dépôt

```
active-directory-windows-server-lab/
├── README.md
├── LICENSE
├── .gitignore
├── assets/                                   # bannière et schéma du labo
├── tp1-annuaire-dns-kerberos-gpo/
│   ├── README.md
│   ├── scripts/Creer-Annuaire.ps1            # création des OU, groupes et comptes
│   └── screenshots/
├── tp2-fichiers-agdlp-laps-sauvegarde/
│   ├── README.md
│   └── screenshots/
└── tp3-durcissement-audit-kerberoasting/
    ├── README.md
    └── screenshots/
```

---

## Auteur

**Hamza El Aouad**, étudiant en B2 Cybersécurité à l'ECE Paris, à la recherche d'une **alternance en cybersécurité, administration systèmes ou support IT**.
GitHub : [@hamzaelaouad24-cmd](https://github.com/hamzaelaouad24-cmd)

Voir aussi : [ipsec-site-to-site-vpn-pfsense](https://github.com/hamzaelaouad24-cmd/ipsec-site-to-site-vpn-pfsense), un VPN IPsec site à site entre deux pare-feux pfSense.

## Licence

Distribué sous licence **MIT**. Voir le fichier [LICENSE](LICENSE).
