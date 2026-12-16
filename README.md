<div align="center">

# 🐧 Linux-Local-Imager

**Récupérez et tenez à jour automatiquement vos images Linux, depuis une simple page web.**

![Plateforme](https://img.shields.io/badge/plateforme-Debian-A81D33?logo=debian&logoColor=white)
![Usage](https://img.shields.io/badge/usage-réseau%20local-blue)
![Licence](https://img.shields.io/badge/licence-GPL--2.0-green)

</div>

---

## 📖 C'est quoi ?

**Linux-Local-Imager** télécharge pour vous des **images Linux** (fichiers `.iso`) et les garde à jour automatiquement. Vous les retrouvez ensuite sur une page web, chez vous.

> 💡 Une image Linux est un fichier qui sert à installer le système Linux sur un ordinateur, un peu comme un disque d'installation de Windows.

## ⚠️ À savoir avant de commencer

> [!WARNING]
> Cet outil est fait pour un **réseau personnel** (chez vous, derrière votre box). Il a été créé avec l'aide d'une IA et sa sécurité n'a pas été éprouvée : **ne l'installez pas sur un serveur accessible depuis internet**.

---

## 💿 Les ISO disponibles

| Catégorie | Distributions |
|-----------|---------------|
| 🟢 **Stable** (usage quotidien) | AntiX, Debian, Fedora, Mageia Linux, Q4OS Trinity |
| 🖥️ **Serveur** (héberger, stocker, virtualiser) | Alpine Linux, OpenMediaVault, Proxmox, Rocky Linux, TrueNAS |
| 🔁 **Rolling release** (toujours les dernières nouveautés) | Arch Linux, CachyOS, Gentoo, Solus, Tails, Void Linux |

<p align="center">
  <img width="1388" height="824" alt="Liste des ISO Linux stables" src="https://github.com/user-attachments/assets/7abe8f24-f43e-4e04-85d4-7452da9c38db" />
  <br>
  <em>Capture 1 : les distributions stables</em>
</p>

<p align="center">
  <img width="1409" height="940" alt="Liste des ISO Linux pour serveur" src="https://github.com/user-attachments/assets/58b7b42a-4763-45ff-bf76-ac0b46580183" />
  <br>
  <em>Capture 2 : les distributions serveur</em>
</p>

<p align="center">
  <img width="1346" height="956" alt="Liste des ISO Linux en rolling release" src="https://github.com/user-attachments/assets/312fac5d-0dea-4cf3-8c30-123930bea784" />
  <br>
  <em>Capture 3 : les distributions en rolling release</em>
</p>

---

## 🚀 Installation

**Ce qu'il vous faut :** un ordinateur sous **Debian**, un accès administrateur (`sudo`), une connexion internet et beaucoup d'espace disque (une ISO pèse souvent plusieurs Go).

**1. Récupérer le projet**

```bash
sudo apt install git
git clone https://github.com/draackaz/Linux-Local-Imager.git
cd Linux-Local-Imager/Script-installation
```

**2. Lancer les deux scripts, dans l'ordre**

| Ordre | À quoi sert le script | Commande |
|:-----:|-----------------------|----------|
| 1️⃣ | Met en place le **site web** | `sudo bash <nom-du-script-site>.sh` |
| 2️⃣ | **Télécharge les ISO** et programme leur **mise à jour automatique** | `sudo bash <nom-du-script-iso>.sh` |

> 💡 Tapez `ls` pour afficher les noms exacts des scripts.

**3. Ouvrir la page**

Depuis un navigateur de votre réseau : `http://<adresse-ip-de-la-machine>:<port>`

> 💡 Pour connaître l'adresse IP de la machine, tapez `hostname -I`.

---

## ❓ Questions fréquentes

<details>
<summary><b>Dois-je m'y connaître en informatique ?</b></summary>
<br>
Quelques notions suffisent : ouvrir un terminal et copier-coller des commandes.
</details>

<details>
<summary><b>Dois-je mettre à jour les ISO moi-même ?</b></summary>
<br>
Non, le second script s'en charge automatiquement.
</details>

<details>
<summary><b>Puis-je l'utiliser sous Windows ou macOS ?</b></summary>
<br>
Non, l'outil s'installe uniquement sur Debian.
</details>

---

## 📄 Licence

Projet distribué sous licence **GNU GPL v2.0** (voir le fichier [LICENSE](LICENSE)).

<div align="center">

🤖 Projet réalisé avec l'aide de l'intelligence artificielle.

</div>
