# Comprendre le mod

Ce guide indique où se trouve chaque partie de Leonida Dispatch et quel fichier ouvrir pour changer quelque chose.

## Les dossiers du projet

| Dossier | Ce qu'il contient |
| --- | --- |
| `scripts/` | Le mod lui-même : c'est ce qui est copié dans le jeu |
| `plugins/` | Les quatre plugins `.asi` prêts à l'emploi, copiés aussi dans le jeu |
| `plugins-source/` | Le code des plugins. Chaque dossier porte le nom du plugin qu'il produit |
| `locales/` | Les textes du mod et du launcher, une langue par fichier |
| `installer/` | Le launcher Windows |
| `docs/` | Le site internet |
| `tests/` | Les tests automatiques, lancés hors du jeu |
| `tools/` | Les outils : contrôle complet, traductions, voix, compilation des plugins |
| `build/` | Fichiers fabriqués sur le PC, absents de GitHub |

## Dans `scripts/`

| Emplacement | Rôle |
| --- | --- |
| `leonida_responder.luau` | Le chef d'orchestre. VISE lance ce fichier, qui charge tous les autres |
| `lib/leonida_responder/` | Tous les systèmes du mod, rangés par thème (détail plus bas) |
| `leonida_responder/` | Les voix, les images et les icônes |

## Les systèmes, thème par thème

Tous ces dossiers sont dans `scripts/lib/leonida_responder/`.

### `commandes/` : manette et clavier

| Fichier | Rôle |
| --- | --- |
| `controls` | Raccourcis clavier par défaut et personnalisés |
| `device` | Détecte si vous jouez à la manette ou au clavier, pour afficher les bons boutons |

### `radio/` : la radio et les voix

| Fichier | Rôle |
| --- | --- |
| `radio` | Le menu de la radio et ses actions |
| `voice` | Lecture des voix du central, du personnage et des unités |
| `voice_packs` | Durée de chaque voix (fichier généré) |

### `affichage/` : tout ce qui s'affiche

| Fichier | Rôle |
| --- | --- |
| `hud` | Affichage de patrouille et messages |
| `menu` | Menu F4 |
| `screens` | Grands panneaux : vestiaire, armurerie, rapport de service |
| `stop_page` | Page du contrôle routier et fiche du conducteur |
| `markers` | Repères des commissariats, des suspects et des appels |
| `intro` | Petites missions d'apprentissage des nouveaux joueurs |
| `ownui` | Lien avec le plugin qui dessine les menus |

### `missions/` : les appels du central

| Fichier | Rôle |
| --- | --- |
| `calls` | La liste des 39 types d'appels : titre, texte, fréquence, danger |
| `dispatch_rotation` | Choix du prochain appel, pour éviter les répétitions |
| `places` | Les lieux : commerces, banques, bars, stations-service |
| `shootout` | Missions à plusieurs suspects armés |
| `scene` | Accidents, dépanneuse et ambulance |
| `radar` | Radar de patrouille et événements au hasard sur la route |

### `controles/` : parler, contrôler, arrêter

| Fichier | Rôle |
| --- | --- |
| `talk` | Caractère et réponses des citoyens |
| `checks` | Identité, plaque, questions, alcootest, fouille |
| `interactions` | Déplacer ou libérer une personne, fouiller un véhicule, le faire remorquer |
| `command` | Viser quelqu'un et lui donner des ordres |

### `suspects/` : leur comportement

| Fichier | Rôle |
| --- | --- |
| `suspect` | Création du suspect d'un appel |
| `pool` | Véhicules et personnages possibles pour les suspects |
| `traffic` | Recherche d'un suspect dans la circulation et fiche du conducteur |
| `types` | Façons de fuir et de se rendre en voiture |
| `foot` | Appels à pied et fuites à pied |
| `mind` | Stress et signes avant une fuite |
| `armed` | Conducteurs armés ou violents après un contrôle |

### `renforts/` : les autres unités

| Fichier | Rôle |
| --- | --- |
| `backup` | Arrivée, conduite et départ des renforts |
| `backup_crew` | Voitures, livrées et uniformes des renforts, équipage SWAT |
| `backupmenu` | Menu rapide des renforts |
| `parked_support` | Unités et blindés garés sur les scènes |
| `roadblock` | Barrages et herses |
| `air_support` | Hélicoptère |
| `partner` | Coéquipier |
| `group` | Fait suivre un agent à pied ou en voiture |

### `garage/` : les véhicules

| Fichier | Rôle |
| --- | --- |
| `showroom` | Le garage : liste, prix, aperçu, achat |
| `shop` | Pièces et peintures d'un véhicule acheté |
| `shopdata` | Couleurs et pièces proposées |
| `kits` | Équipement police de deux voitures |
| `modscan` | Lecture des pièces et livrées d'un véhicule |
| `vehicle_names` | Noms des véhicules |

### `gyrophares/` : feux et circulation

| Fichier | Rôle |
| --- | --- |
| `lights` | Gyrophares et sirène |
| `yield` | La circulation s'écarte devant vous |

### `carriere/` : votre personnage

| Fichier | Rôle |
| --- | --- |
| `career` | Réputation, tribunal et rapport de service |
| `uniform` | Tenues de service et relation avec la police |
| `locker` | Vestiaire : armes, protections, soins, réparation |
| `modify` | Accessoires des armes |
| `officer` | Jouer un agent du commissariat (expérimental) |

### `langues/` : les traductions

| Fichier | Rôle |
| --- | --- |
| `locale` | Traduit les textes au moment de les afficher |
| `locale_font` | Affiche les accents et le chinois |
| `languages`, `lang_fr`, `lang_en`, `lang_es`, `lang_zh_cn`, `locale_glyphs` | Fichiers générés : **ne pas les modifier à la main** |

### `technique/` : la mécanique interne

| Fichier | Rôle |
| --- | --- |
| `native` | Lien avec les plugins : armes et tenues |
| `resume` | Reprend l'intervention en cours si le script est rechargé |
| `store` | Enregistre la carrière et les réglages petit à petit, sans figer le jeu |
| `spawn` | Empêche les animaux d'apparaître pendant le service |
| `teleport` | Positions enregistrées et téléportation |
| `measure` | Mesure des ralentissements, notée dans `vise.log` |

## Je veux changer…

| Quoi | Où |
| --- | --- |
| La fréquence ou le texte d'un appel | `missions/calls.luau` : `weight` règle la fréquence |
| Les voitures et uniformes des renforts | `renforts/backup_crew.luau` : `C.BACKUP_FLEET` |
| Le prix ou l'expérience demandée pour une voiture | `garage/showroom.luau` |
| Le prix du gilet, des soins ou des munitions | `carriere/locker.luau` |
| Les grades | `scripts/leonida_responder.luau` : `C.RANKS` |
| Les raccourcis clavier par défaut | `commandes/controls.luau` : `C.KEYBIND_DEFAULTS` |
| Un texte ou une traduction | `locales/*.json`, puis `python tools/build-locales.py` |
| L'apparence du launcher | `installer/Installer.cs` |

Après un changement, lancez `.\tools\verifier.ps1` : il contrôle tout le mod en une dizaine de secondes.

## Le nom `leonida_responder`

Le script, son dossier, ses modules et la sauvegarde (`scripts/.data/leonida_responder.json`) portent le même nom, et deux plugins lisent cette sauvegarde. Si vous changez ce nom, changez-le partout : dans `scripts/`, dans `plugins-source/leonida_fr_swat/src/main.cpp`, dans `tools/patch-save-path.py` et dans `installer/`.

Jusqu'à la FR.3.36, tout s'appelait `leonida_patrol`. Le launcher renomme la sauvegarde d'un joueur pendant la mise à jour et garde une copie de l'originale à côté.

## Origine

Leonida Dispatch (dont Leonida First Responder est issu) est une version modifiée de Leonida Patrol, de Zockernext et ses contributeurs, sous licence [GPL-3.0](LICENSE). Jusqu'à la FR.3.36, les modules étaient tous dans `scripts/lib/` et s'appelaient `leonida_patrol_<nom>.luau`. Ils ont gardé leur `<nom>`, ce qui permet de les comparer avec le projet d'origine. Voir les [crédits](https://fritix8477.github.io/leonida-dispatch/credits/).
