<div align="center">

# 🐧 Linux-Local-Imager

**Récupérez et tenez à jour automatiquement vos images Linux, depuis une simple page web.**

![Plateforme](https://img.shields.io/badge/plateforme-Debian-A81D33?logo=debian&logoColor=white)
![Usage](https://img.shields.io/badge/usage-réseau%20local-blue)
![Licence](https://img.shields.io/badge/licence-GPL--2.0-green)
![Créé avec l'IA](https://img.shields.io/badge/créé%20avec-IA-8A2BE2)

</div>

---

## 📑 Sommaire

- [À quoi ça sert ?](#-à-quoi-ça-sert-)
- [Avertissement de sécurité](#️-avertissement-de-sécurité)
- [Fonctionnalités](#-fonctionnalités)
- [Les ISO Linux téléchargées](#-les-iso-linux-téléchargées)
- [Contenu du dépôt](#-contenu-du-dépôt)
- [Installation](#-installation)
- [Utilisation](#️-utilisation)
- [Mises à jour automatiques](#-mises-à-jour-automatiques)
- [Petit lexique](#-petit-lexique)
- [Questions fréquentes](#-questions-fréquentes)
- [Contribuer](#-contribuer)
- [Licence](#-licence)

---

## 📖 À quoi ça sert ?

**Linux-Local-Imager** est un outil qui télécharge et met à jour automatiquement des **images Linux** (fichiers `.iso`), et qui les rend accessibles depuis une page web hébergée sur votre réseau.

Une image Linux est un fichier qui permet d'installer le système d'exploitation Linux sur un ordinateur, un peu comme un disque d'installation de Windows, mais pour Linux.

**Pourquoi l'utiliser ?**

- 🕒 Vous ne cherchez plus les téléchargements sur chaque site officiel.
- 🔄 Vos ISO restent à jour sans y penser.
- 🏠 Tout est centralisé chez vous, sur votre réseau personnel.
- 💾 Pratique pour préparer des clés USB d'installation ou installer des machines virtuelles.

---

## ⚠️ Avertissement de sécurité

> [!WARNING]
> Cet outil est conçu pour être utilisé **uniquement sur un réseau personnel** (par exemple, chez vous, derrière votre box internet).
>
> Il a été créé avec l'aide d'une intelligence artificielle et sa sécurité n'a pas été prouvée. Par précaution, **il est déconseillé de l'installer sur un serveur distant**, c'est-à-dire un ordinateur situé ailleurs et accessible depuis internet.

---

## ✨ Fonctionnalités

- ✅ Installation **automatique** grâce à deux scripts
- ✅ **Site web** pour consulter et utiliser l'outil
- ✅ Téléchargement automatique des **ISO** de nombreuses distributions
- ✅ **Mises à jour automatiques** des ISO
- ✅ Conçu pour un usage **local** (réseau personnel)

---

## 💿 Les ISO Linux téléchargées

Les distributions sont classées en trois catégories.

| Catégorie | Pour qui ? | Distributions |
|-----------|------------|---------------|
| 🟢 **Linux Stable** | Usage quotidien, peu de changements | AntiX, Debian, Fedora, Mageia Linux, Q4OS Trinity |
| 🖥️ **Serveur** | Héberger des services, stocker des fichiers, virtualiser | Alpine Linux, OpenMediaVault, Proxmox, Rocky Linux, TrueNAS |
| 🔁 **Rolling Release** | Toujours les dernières nouveautés (mises à jour en continu) | Arch Linux, CachyOS, Gentoo, Solus, Tails, Void Linux |

### 📸 Aperçu

<p align="center">
  <img width="1388" height="824" alt="Liste des ISO Linux stables" src="https://github.com/user-attachments/assets/7abe8f24-f43e-4e04-85d4-7452da9c38db" />
  <br>
  <em>Capture 1 : les distributions Linux stables </em>
</p>

<p align="center">
  <img width="1409" height="940" alt="Liste des ISO Linux pour serveur" src="https://github.com/user-attachments/assets/58b7b42a-4763-45ff-bf76-ac0b46580183" />
  <br>
  <em>Capture 2 : les distributions Linux orientées serveur</em>
</p>

<p align="center">
  <img width="1346" height="956" alt="Liste des ISO Linux en rolling release" src="https://github.com/user-attachments/assets/312fac5d-0dea-4cf3-8c30-123930bea784" />
  <br>
  <em>Capture 3 : les distributions Linux en rolling release (mises à jour continues)</em>
</p>

---

## 📂 Contenu du dépôt

```text
Linux-Local-Imager/
├── Script-installation/   # Les deux scripts d'installation
├── LICENSE                # Licence GPL-2.0
└── README.md              # Ce fichier
```

---

## 🚀 Installation

### Ce qu'il vous faut

- 🐧 Un ordinateur ou un serveur sous **Debian**
- 🔑 Un accès **administrateur** (compte `root` ou commande `sudo`)
- 🌐 Une **connexion internet** pour télécharger les ISO
- 💽 **Beaucoup d'espace disque** : une ISO pèse souvent plusieurs gigaoctets
- 📦 L'outil **Git** pour récupérer le projet (`sudo apt install git`)

### Étape 1 : récupérer le projet

```bash
git clone https://github.com/draackaz/Linux-Local-Imager.git
cd Linux-Local-Imager/Script-installation
```

Les deux scripts d'installation se trouvent dans ce dossier. Pour les voir :

```bash
ls
```

### Étape 2 : lancer les deux scripts

L'installation repose sur **deux scripts** (de petits programmes) à lancer dans l'ordre :

| Ordre | Rôle du script | Commande |
|:-----:|----------------|----------|
| 1️⃣ | Met en place le **site web** de l'outil, c'est-à-dire la page depuis laquelle vous l'utilisez. | `sudo bash <nom-du-script-site>.sh` |
| 2️⃣ | **Télécharge les ISO** et programme leur **mise à jour automatique**. | `sudo bash <nom-du-script-iso>.sh` |

> 💡 Remplacez `<nom-du-script-site>` et `<nom-du-script-iso>` par les noms des fichiers affichés par la commande `ls`.

---

## 🖱️ Utilisation

1. Une fois l'installation terminée, ouvrez un navigateur sur un appareil de votre réseau.
2. Rendez-vous à l'adresse de l'outil : `http://<adresse-ip-de-la-machine>:<port>`
3. Parcourez les distributions disponibles et récupérez l'ISO dont vous avez besoin.

> 💡 Pour connaître l'adresse IP de la machine, tapez `hostname -I` dans un terminal.

---

## 🔄 Mises à jour automatiques

Le second script programme une **tâche automatique** : vos ISO sont régulièrement vérifiées et remplacées par les versions les plus récentes. Vous n'avez rien à faire.

---

## 📚 Petit lexique

| Terme | Explication simple |
|-------|--------------------|
| **Linux** | Un système d'exploitation libre, alternative à Windows ou macOS. |
| **Debian** | Une distribution Linux réputée pour sa stabilité, sur laquelle fonctionne cet outil. |
| **Distribution** | Une « version » de Linux, avec son style et ses outils (Debian, Fedora…). |
| **ISO** | Un fichier qui contient tout ce qu'il faut pour installer un système. |
| **Script** | Un petit programme qui exécute automatiquement une série d'actions. |
| **Serveur** | Un ordinateur qui fournit un service (stockage, site web…) à d'autres appareils. |
| **Réseau local** | L'ensemble des appareils connectés à votre box à la maison. |
| **Rolling release** | Une distribution mise à jour en continu, sans grandes versions successives. |

---

## ❓ Questions fréquentes

<details>
<summary><b>Puis-je l'installer sur un serveur accessible depuis internet ?</b></summary>
<br>
Ce n'est pas recommandé. Linux-Local-Imager a été créé avec l'aide d'une IA et sa sécurité n'a pas été prouvée. Gardez-le sur votre réseau personnel.
</details>

<details>
<summary><b>Faut-il des connaissances en informatique ?</b></summary>
<br>
Quelques notions de base suffisent : ouvrir un terminal et copier-coller des commandes.
</details>

<details>
<summary><b>Combien d'espace disque faut-il prévoir ?</b></summary>
<br>
Cela dépend du nombre de distributions téléchargées. Une image ISO pesant généralement entre 1 et 5 Go, prévoyez une cinquantaine de gigaoctets d'espace de stockage.
</details>

<details>
<summary><b>Quel système d'exploitation faut-il pour installer l'outil ?</b></summary>
<br>
Un ordinateur sous <b>Debian</b>. L'outil n'est pas prévu pour Windows ou macOS.
</details>

---

## 🤝 Contribuer

Les suggestions et corrections sont les bienvenues :

1. Ouvrez une **issue** pour signaler un problème ou proposer une idée.
2. Ou proposez directement une **pull request** avec vos modifications.

---

## 📄 Licence

Ce projet est distribué sous licence **GNU GPL v2.0**. Le texte complet est disponible dans le fichier [LICENSE](LICENSE).

---

<div align="center">

🤖 Projet réalisé avec l'aide de l'intelligence artificielle.

</div>
