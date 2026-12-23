# Contribuer à Leonida Dispatch

Les retours de joueurs, les idées de missions et les contributions au code sont les bienvenus. Leonida Dispatch est maintenu par Fritix. Les contributions et ressources utilisées sont présentées sur la [page des crédits](https://fritix8477.github.io/leonida-dispatch/credits/).

## Participer à la communauté

- [Discussions](https://github.com/Fritix8477/leonida-dispatch/discussions) pour les questions, échanges entre joueurs et idées générales.
- [Issues](https://github.com/Fritix8477/leonida-dispatch/issues) pour signaler un bug reproductible ou proposer une amélioration précise.
- [Releases](https://github.com/Fritix8477/leonida-dispatch/releases/latest) pour télécharger la dernière version.

## Signaler un problème

Indiquez les versions de Leonida Dispatch et de VISE, le runner utilisé, le mode de service, les commandes utilisées et les étapes pour reproduire le problème. Le fichier `vise.log`, accessible depuis le launcher, permet d'ajouter les messages utiles au diagnostic. Retirez les informations personnelles et les chemins privés de vos extraits.

## Contribuer au code

1. Créez un fork et une branche de travail.
2. Présentez les changements et le comportement attendu dans votre pull request.
3. Lancez `.\tools\verifier.ps1`, puis vérifiez le chargement du mod et les fonctionnalités concernées au clavier et à la manette lorsque vous avez accès au jeu.

Les scripts sont écrits en Luau et les plugins comportent du code natif. Préservez les identifiants de commandes, les variables dynamiques des traductions et les licences des composants repris du projet d'origine.

## Installation manuelle

1. Installez VISE pour votre runner avec `Install-VISE.cmd` du [VISE Runner Bundle](https://github.com/letilav0/VISE/releases).
2. Si vous aviez la FR.3.36 ou une version plus ancienne, supprimez `scripts/leonida_patrol.luau`, le dossier `scripts/leonida_patrol/` et les fichiers `scripts/lib/leonida_patrol_*.luau`, puis renommez `scripts/.data/leonida_patrol.json` en `leonida_dispatch.json` pour garder votre carrière.
3. Copiez le contenu du dossier [scripts/](scripts) dans le dossier `scripts/` de VISE. Copiez également [leonida_native.asi](plugins/leonida_native.asi), [leonida_rs.asi](plugins/leonida_rs.asi), [leonida_fr_swat.asi](plugins/leonida_fr_swat.asi) et [leonida_ui.asi](plugins/leonida_ui.asi) dans `plugins/`.
4. Dans la section `[vise]` de `vise.ini`, activez `enable_overlay = true` et utilisez au moins `max_source_bytes = 262144` et `tick_hz = 144`.
5. Lancez le jeu. La ligne `leonida_dispatch: loaded` dans `vise.log` confirme le chargement du mod.

## Code source

Le [guide du mod](GUIDE-DU-MOD.md) décrit chaque dossier et chaque module.

| Emplacement | Contenu |
| --- | --- |
| [scripts/leonida_dispatch.luau](scripts/leonida_dispatch.luau) | Entrée chargée par VISE, limitée à 262 144 octets : un nouveau système va dans son propre module |
| [scripts/lib/leonida_dispatch/](scripts/lib/leonida_dispatch) | Modules Luau, rangés par thème : missions, renforts, garage, radio, etc. |
| [scripts/leonida_dispatch/voice/](scripts/leonida_dispatch/voice) | Voix radio au format Opus |
| [plugins-source/leonida_fr_swat/](plugins-source/leonida_fr_swat) | `leonida_fr_swat.asi` en C++ : armes SWAT et lecture des tenues |
| [plugins-source/leonida_rs/](plugins-source/leonida_rs) | `leonida_rs.asi` en Rust : renforts, vestiaire, circulation, partenaire, téléportation et voix radio |
| [plugins-source/leonida_ui/](plugins-source/leonida_ui) | `leonida_ui.asi` en Rust : affichage |
| [tests/](tests) | Tests hors jeu, exécutés par le simulateur de VISE |
| [tools/](tools) | Contrôle, compilation des plugins, traductions et voix |
| [installer/](installer) | Lanceur Windows et script de compilation |

`leonida_native.asi` est distribué en binaire (version 0.4.23). Le dépôt contient une version antérieure de ses sources, dans `plugins-source/leonida_fr_swat/` : ne le recompilez pas à partir de là. Le nom de la sauvegarde y a été adapté avec [tools/adapter-plugin-natif.py](tools/adapter-plugin-natif.py), qui décrit la modification.

## Outils

Le contrôle complet lance les tests, la validation statique, la recherche de noms non déclarés, la vérification de la taille des scripts et celle de `mods.json`. Il dure une dizaine de secondes et travaille sur une copie temporaire.

```powershell
.\tools\verifier.ps1
```

Ajoutez `-Filtre radio` pour ne lancer que les tests dont le nom contient ce mot. Il faut Python 3 et :

- un SDK VISE 0.9.0, cherché dans `..\outils\vise-sdk-0.9.0`, sinon à indiquer avec `-Sdk "<dossier>"` ;
- une installation de VISE, cherchée dans `%USERPROFILE%\Desktop\VODKA`, sinon à indiquer avec `-Vise "<dossier>"`.

Les plugins se compilent dans `build\plugins` avec Visual Studio Build Tools (C++) et Rust, cherché dans `..\outils\rust`. CMake n'est pas nécessaire. L'option `-Installer` copie le résultat dans `plugins/`.

```powershell
.\tools\build-plugins.ps1 -Plugin tous
```

Pour compiler l'installateur sous Windows, placez l'archive VISE Runner Bundle dans `installer/vise-bundle.zip`, puis exécutez la commande suivante depuis la racine du dépôt avec Windows PowerShell. Le script utilise le compilateur .NET Framework et produit `LeonidaDispatchLauncher.exe` à la racine.

```powershell
.\installer\build-installer.ps1
```

Le code est sous licence [GPL-3.0](LICENSE).
