# Changelog

All notable changes to Leonida Dispatch. Versions follow `MAJOR.MINOR.PATCH`.

Le mod s'appelait « Leonida Patrol FR » jusqu'à la version FR.3.35. Les anciennes notes conservent ce nom.

Things marked *(experimental)* use game functions that are not fully verified
yet: if something misbehaves, please open an issue with your `vise.log`.

## Leonida First Responder (unreleased)

Phase 1 of the build plan: the core loop opened up to other modders.

- Callout API: callout packs add calls, agencies and stations through `vise.exports`, and hear duty, calls, arrests and bookings through `vise.events`. Guide: [CALLOUT-API.md](CALLOUT-API.md).
- Example callout pack with three calls built on the API alone: package theft, bail jumper, loud party.
- Agencies, stations and impound lots now live in one data file (`scripts/lib/leonida_responder/data/agencies.luau`). Going on duty assigns you to the nearest station's agency, and you wear its uniform unless you picked one in the locker.
- Phase 2, in progress:
  - Stop anyone on foot: walk up to a person and press the stop key, or hold your gun on them. They get a full record and may comply, lie or run.
  - World records: a person or car you meet again keeps the same name and history for the session.
  - BOLOs: a suspect who gets away gets a warrant. The radar flags their car, you're told when you pass them, and the MDT lists them. Booking them closes the BOLO.
  - Pursuit director: long chases wear drivers down, and you're warned before you lose sight of the suspect.
  - Tiered backup: units come from the agency whose area you're in, wearing its uniform, with its badge on the radio.
- Phase 3:
  - Ambient world events between calls: fights, bag snatches and drunks you come across on patrol. Get close and they become a stop.
  - Dispatch voice for the new calls, borrowing fitting clips; callout packs can name a clip too. A BOLO hit on the radar is announced by voice.
  - Show your badge (radio, Citizen): someone you're walking up to stops, though a guilty one may run.
  - Evidence markers: numbered tents on screen where a search or frisk found something, and on bodies until the coroner takes them.
  - Three more agencies (Vice-Dale PD, Leonida Highway Patrol, Port Gellhorn PD), and every impound area belongs to an agency, so backup and radio badges follow where you are.
  - Traffic event messages are fully translated (English players saw "Arretez-le").
- Earlier in this version: coroner, spike-strip and helicopter fixes, pursuit tactics, license close-up, impound and booking with an arrest report, four new callouts (domestic, fight, burglary, vandalism), and the on-board computer (MDT).
- Off the radio:
  - In-car computer: press Alt+C (pad: hold D-pad Down) during a stop. One screen shows the person's photo, identity, record, plate and last answers, with every stop action beside them. Questions, tickets and the vehicle search are pages in it. The radio menu still works.
  - Real ID photos: during the license close-up the UI plugin takes a picture of the person's face and puts it on their ID card and in the computer. Needs the `leonida_ui` plugin; HDR screens are not supported yet.
  - NPCs speak: drivers, people on foot, crash drivers and the other party in a call say their answers out loud in English, in one of four voices that matches their sex. Lines with names or items in them stay text only. Turn it off in Settings with "Voices of citizens".
  - Sixteen more ticket reasons: seatbelt, phone, window tint, broken light, hit and run, street racing, wrong way, fuel drive-off, failure to yield, following too close; on foot, jaywalking, littering, disturbing the peace, vandalism, trespass and fleeing an officer. What you notice at the window (no seatbelt, phone in hand…) is told when you ask for papers.

## FR 1.1.12-fr.3.38

- Moins de saccades : la carrière et les réglages s'enregistrent maintenant une valeur à la fois. Une prise de service, une faute ou la fin d'une intervention pouvait déclencher une dizaine d'écritures dans la même image.
- Le menu F4 est consulté dix fois par seconde au lieu d'une fois par image : moins de lectures sur le disque pendant toute la patrouille.
- `vise.log` indique quand le disque ralentit un enregistrement.

## FR 1.1.12-fr.3.37

- Fichiers du mod rangés par thème dans `scripts/lib/leonida_dispatch/` : missions, renforts, garage, radio, carrière, etc. Aucun changement en jeu.
- Le script, son dossier et la sauvegarde s'appellent maintenant `leonida_dispatch`. Le launcher reprend votre carrière et vos réglages pendant la mise à jour, et garde une copie de l'ancienne sauvegarde.
- `leonida_native.asi` et `leonida_fr_swat.asi` lisent la sauvegarde sous son nouveau nom.
- Nouveau guide pour s'y retrouver dans le code : `GUIDE-DU-MOD.md`.
- Pour revenir à la FR.3.36 ou à une version plus ancienne, désinstallez d'abord celle-ci depuis le launcher.

## FR 1.1.12-fr.3.36

- Le mod change de nom et devient **Leonida Dispatch**, avec une nouvelle bannière et une nouvelle icône. Carrière, réglages et raccourcis sont conservés.
- Launcher entièrement redessiné : onglets en haut de la fenêtre, grande bannière, bouton de lancement plus visible et état de l'installation toujours affiché en bas.
- Dépôt et site renommés : `github.com/Fritix8477/leonida-dispatch`. Depuis un ancien launcher, passez par la page de la release pour télécharger cette version.
- Textes français relus en entier : phrases mal traduites, accents manquants et tutoiement mélangé au vouvoiement corrigés.
- Anglais, espagnol et chinois : les phrases dont le sens était faux sont corrigées.
- Réponse du central après un contrôle d'identité, état de l'ambulance et de la dépanneuse sur un accident, tenues NOOSE et livrées : ces messages sont maintenant traduits dans les quatre langues.
- Les grades et les coéquipiers s'appellent désormais « Agent » au lieu d'« Officier » en français.
- Renforts : à la fin d'une intervention, les agents remontent et repartent. Un véhicule que personne ne peut reprendre est retiré au lieu de rester sur place.
- Renforts de patrouille plus variés : surtout des Stanier et des Lowline, parfois un Buffalo ou un Montagne, avec plusieurs livrées et les uniformes de six services. Les voitures des barrages en profitent aussi.
- Renfort SWAT : trois agents par blindé, chacun avec un Duke 556. Ils descendent ensemble sur place et engagent les suspects *(experimental)*.
- Les agents en renfort ne sont plus invincibles.
- Vapid Montagne : la version de police remplace une version de garde-côtes dont la rampe de toit restait éteinte. Reprenez le véhicule au garage pour l'obtenir *(experimental)*.

## FR 1.1.12-fr.3.35

- Changement de tenue : la lecture du catalogue de vêtements ne fige plus le jeu pendant deux à trois secondes.
- Moins d'à-coups pendant une intervention : la sauvegarde du mod n'est écrite que lorsque la situation change, au lieu de chaque seconde.
- Soutien aérien : l'hélicoptère et son pilote sont retirés lors d'un rechargement du script, y compris s'ils étaient encore en train d'arriver.
- `vise.log` indique désormais quelle partie du mod est en cause lorsqu'une image dépasse 100 ms.
- Script principal allégé d'un quart et réparti dans des modules, sans changement de commandes ni de réglages.

## FR 1.1.12-fr.3.34

- Nouvelle bannière officielle FRITIX sur le launcher, le README, le site et les aperçus de partage.
- Nouvelle icône de l'application assortie à la bannière.

## FR 1.1.12-fr.3.33

- Barrages avec une herse centrale prioritaire, extensions latérales selon la largeur de la route et nouvel emplacement en cas de déploiement interrompu.
- Mise en scène des barrages avec véhicule de police et agent à proximité, chargés dans la zone accessible au joueur puis positionnés sur un emplacement vérifié.
- Blindés NOOSE stationnés près des interventions tactiques et renforts SWAT en Riot sur les appels concernés.
- Retour des repères individuels des suspects armés, retirés dès leur neutralisation ou leur disparition.

## FR 1.1.12-fr.3.32

- Barrages routiers avec herses sur la trajectoire des véhicules en fuite, obstacles et véhicule de police selon la place disponible, ainsi que pose manuelle de herse à pied *(experimental)*.
- Détection du franchissement par les pneus du seul suspect poursuivi et confirmation de la crevaison avant le ralentissement.
- Demande de soutien aérien, retrait des barrages, libération des renforts, statut disponible/occupé et historique des transmissions depuis la radio.
- Poursuites et renforts de poursuite plus fréquents, avec accès au 10-80 coordonné en service SWAT et nouvelles annonces doublées dans les quatre langues.

## FR 1.1.12-fr.3.31

- Retrait des repères individuels des suspects pendant les fusillades.
- Renforts de trois patrouilles et d'une unité tactique NOOSE, demandes en attente et retrait automatique des unités après l'intervention.
- Retour au catalogue de personnalisations 1.1.13, avec les pièces, les 16 couleurs et les livrées propres à chaque modèle, dont 22 pour la Montagne.
- Suppression de la lecture des couleurs et kits sur les véhicules de passage. Personnalisation des véhicules SWAT dans le garage.

## FR 1.1.12-fr.3.30

- Meilleure récupération des suspects armés au point d'apparition, avec repères individuels et nettoyage des acteurs inaccessibles pour éviter les objectifs bloqués.
- Protection contre les étoiles de recherche aux commissariats, y compris hors service.
- Trois nouvelles interventions : renfort de poursuite, embuscade contre une patrouille et renfort tactique NOOSE, avec annonces radio dans les quatre langues.
- Présence variable de policiers et d'unités SWAT sur les scènes armées, renforts en cours d'intervention et hélicoptère de poursuite *(experimental)*.
- Correction du choix et de la sauvegarde des livrées, restauration des livrées de base et sauvegarde des anciennes personnalisations de peinture et livrée.

## FR 1.1.12-fr.3.29

- Intégration ciblée des nouveautés 1.1.7 à 1.1.12 : quatre commissariats avec garages, neuf grades, nouveaux uniformes, rotation de caméra et choix de livrées en aperçu.
- Fouilles de véhicules par compartiment, suivi et attente des citoyens, retrait des menottes, verbalisation après arrestation et maintien du contrôle après remorquage.
- Nouvelles interventions conducteur à contresens et policier en détresse (11-99), huit annonces vocales localisées et alarme de détresse.
- Préparation anticipée des fusillades, engagement des suspects dès l'approche et saisie des armes en patrouille classique comme en SWAT.
- Mise à jour des plugins natifs et nouveau renderer de menus, améliorations des gyrophares, dépanneuse et accessoires de la Duke 556/VF5.

## FR 1.1.6-fr.3.28

- Site officiel de Leonida Patrol FR entièrement modernisé, avec écoute des doublages en quatre langues.
- Identité du projet Fritix, page des crédits dédiée et accès aux crédits depuis le launcher.

## FR 1.1.6-fr.3.27

- Doublage radio préenregistré en français, anglais, espagnol et chinois simplifié, sélectionné automatiquement avec la langue du jeu.
- Voix distinctes pour le central, les protagonistes et les unités de renfort, avec les variantes de tous les appels et les indicatifs de plaque.
- Durées audio mesurées pour chaque langue et repli sur les enregistrements précédents lorsqu'une réplique localisée est absente du catalogue.

## FR 1.1.6-fr.3.26

- Rotation persistante des interventions et des lieux, aléatoire indépendant du reste du gameplay.
- Poursuites, interventions armées et accidents favorisés, avec pénalisation des types récemment proposés.
- Sélection des destinations compatibles et évitement des lieux récemment proposés, y compris après un redémarrage.
- Documentation du diagnostic LARP et de l'avertissement rpcrt4.dll.

## FR 1.1.6-fr.3.25

- Radio compacte avec rendu allégé et notifications d'origine en bas au centre.
- Raccourci Y pour parler directement à un citoyen ou à un agent à pied.
- Protection contre l'indice de recherche réappliquée tout au long du service, avec restauration des paramètres d'origine en fin de service.

## FR 1.1.6-fr.3.24

- Interface de patrouille multilingue : français (par défaut), anglais, espagnol et chinois simplifié.
- Sélecteur de langue dans la radio, le menu F4 et le lanceur.
- Catalogues de textes indépendants, affichage Unicode avec atlas de glyphes sous licence OFL.
- Conservation de la progression, des commandes et des identifiants de mission.

## FR 1.1.6-fr.3.23

- Radio persistante pendant les actions et les dialogues, avec conservation du choix et du compte rendu.
- Les documents, resultats des controles et reponses des citoyens sont affiches dans un panneau independant.
- Acceptation et refus directs des appels au clavier et a la manette, egalement disponibles dans le menu du central.
- Rendu de la radio allege et suppression d'appels de blocage des commandes redondants.

## FR 1.1.6-fr.3.22

- Radio de service interactive avec navigation à la manette et au clavier : central, interactions citoyennes, renforts, équipement, véhicule et paramètres.
- Le contrôle routier, les dialogues à pied et les enquêtes utilisent une sélection d'action indépendante. Les comptes rendus, les documents et la ligne sélectionnée sont conservés.
- Acceptation ou refus des appels, choix d'une mission depuis la radio et ordres explicites au suspect.
- Raccourcis modifiables en jeu et profils AZERTY / QWERTY, enregistrés dans la sauvegarde de paramètres existante.
- Archive de fichiers pour l'installation manuelle et les gestionnaires de mods, sans exécutable de launcher obligatoire.

## FR 1.1.6-fr.3.21

- Le garage ignore les anciens aperçus retirés ou invalides et attend brièvement si un véhicule réel bloque la sortie.
- Le réapprovisionnement SWAT recharge les protections, les soins et les munitions sans reconstruire la tenue.
- Magasin d'uniformes SWAT avec les tenues NOOSE lourde et légère et une action pour rééquiper la tenue.

## FR 1.1.6-fr.3.20

- Integration de la base officielle 1.1.6, du plugin leonida_rs et des ameliorations des renforts, des commandes et du chargement.
- Conservation du launcher Fritix, du garage par categories, des livrees, du SWAT et des interventions FR.
- Le journal de performance facultatif ecrit maintenant dans vise.log.

## FR 1.1.5-fr.3.19

- Intégration des correctifs officiels 1.1.4 et 1.1.5, dont le HUD de retour après les services de secours, les tentatives de menottes limitées et la sélection du menu de contrôle conservée.
- Nouveau launcher Fritix avec tableau de bord, paramètres en deux colonnes, raccourcis clavier, suivi des versions et diagnostic.
- Journal de performances facultatif, désactivé par défaut pour les patrouilles normales, accessible depuis les paramètres.
- Garage FR, équipement NOOSE, interventions supplémentaires et commandes préservés.
## Unreleased

## 1.1.6 – 2026-12-19

### Changed
- **The mod now needs a second plugin, `leonida_rs.asi`.** The launcher installs it; restart the game once. Teleport, partner handling, traffic making room, car parts, backup driving, locker room and radio voice run in it.
- **Backup** starts behind you on your own road, based on the way you just drove, and pulls up closer to you.
- **Backup officers** can no longer be taken along as your partner.
- **"Secure the lane":** the unit parks behind your car, a little out into the lane.
- **Pursuit units** drive off once the suspect is in handcuffs.
- **Command prompt** is back as the game's own group at the bottom right.
- **Prisoner transport** is always white.
- **Tow truck** has a fixed truck body instead of a random one.
- The launcher installs the newest VISE release every time you install the mod (VISE 0.8.0 or newer). Without a connection it uses the VISE 0.8.0 it carries.

### Improved
- Fewer frame drops near suspects and during traffic stops.
- The car showroom brings your patrol car in a few seconds instead of about 20.
- You can talk to a suspect as soon as you lower your weapon.
- "Secure the lane" gets a stuck unit to the scene sooner.

### Fixed
- The light bar stays on after you leave the car, without a hidden driver.
- Handcuffs sit on the wrists behind the back instead of in front of the body.
- The command line stays visible while a document card is open.

## 1.1.5 – 2026-12-18

Hotfix on top of 1.1.4.

### Fixed
- **HUD gone after calling prisoner transport, a tow truck or an ambulance** (bug in 1.1.4): the mod stopped running, so you could no longer talk to anyone or pull anyone over.
- **Stutter after an arrest:** when the game refuses the handcuffs object, the mod now gives up after a few seconds instead of retrying every 2 seconds. In that case the suspect wears no visible handcuffs.
- **Stop menu:** the selection no longer jumps back to the first entry after each action.

### Changed
- The measurement log for testers now shows which part of the mod takes time.

## 1.1.4 – 2026-12-18

Hotfix on top of 1.1.3 (tag `v1.1.3`).

### Changed
- **Starting money is $750** (was $500). Only for a new save; an existing save keeps its money.

### Added
- **Measurement log for testers** (no effect on gameplay): the mod writes timing and list sizes to
  `logs\leonida_patrol_measure.log` in your game folder, next to `plugins\`. It needs the new
  `leonida_native.asi` (0.4.23) and a restart of the game. Please send this file when we ask for it.

## 1.1.3 – 2026-12-18

Compared with 1.1.2 (tag `v1.1.2`). Status tags: *(experimental)* uses game functions that are not fully verified; *(not tested yet)* was built and checked offline but not yet played through in the game.

### Added
- **Armory (locker room):** buy each weapon once and keep it. No more duty kits. Pick your duty loadout (one sidearm, the taser at $75, one long gun, one melee weapon: knife or baton). It is saved and handed out at the start of every shift. *(experimental)*
- **Armory, fullscreen store:** a card and a picture for every weapon.
- **Armory, modify view:** Space / X on your pistol opens a close look. The weapon floats in front of your officer, and you can mount attachments. Duke 556 works in-game; shotgun and VF5 are not checked yet. *(experimental)*
- **Prisoner transport:** after an arrest the stop menu has **Call prisoner transport**. A van arrives, an officer takes the prisoner to it and drives off. *(experimental)*
- **Backup menu:** hold D-pad Up on duty (Alt+B or F4) and pick a unit from pictures at the bottom of the screen. Driving stays yours while it is open. *(experimental)*
- **Backup, situation-aware:** send two units after a fleeing car, or have a unit park behind the car you stopped. Up to three units at once. Roadblocks are not available yet. *(experimental)*
- **Suspect personalities:** coward, hothead, gambler, cold pro, drunk, loudmouth, runaway, stubborn, maniac or clever. They change how a driver flees and when they give up. *(experimental)*
- **Own map symbols:** stations, suspects, calls, prisoners, your partner, backup, radar hits, the showroom and your parked car. *(experimental)*
- **Suspect marker:** it shrinks with distance and sits above the car. A target off screen shows as a dot at the screen edge with the distance. *(experimental)*
- **Dispatch:** a new female voice for dispatch and the other units, with a clearer radio sound, much louder than before. *(not tested yet)*
- **Dispatch calls:** every call has three written wordings.
- **Launcher:** new **Check for updates** button. The launcher downloads the mod files of its version from this repository on first install (internet needed), checks every file, and skips files it already has. *(GitHub download not tested yet)*
- **Body armour:** buying it in the locker room also gives you the game's Body Armor vest on the item wheel. Needs VISE 0.7 or newer. *(experimental)*

### Changed
- **Backup units** come from around the chase, often ahead of the suspect, and join as it reaches them. A patrol car already nearby takes the call before a new one is sent. Units keep a 40 m minimum spacing from each other and from parked cars. A unit left behind catches up and drives behind you. A unit that does not show up is tried a second time. *(experimental)*
- **Tow truck** starts 40 to 90 m away and no longer deletes a car that drove off. *(not tested yet)*
- **Suspects on foot** run instead of walk, and become a vehicle chase if they take a car. They spawn at street level, not on shop roofs. *(experimental)*
- **Getaway drivers** drive like the game's own: slightly slower, no swerving off the road, and a new escape order only when the car is really stuck. *(experimental)*
- **Arrests:** the driver is pulled out of the car, an arrest animation plays, and the person is handcuffed. The weapon is put away first. *(experimental)*
- **Hands up** when you pull someone over, and they stay up while you aim. *(experimental)*
- **Traffic stops:** the car pulls over to the side. Cars make way for your patrol car and lights, one after another.
- **Story missions pause while you are on duty.** Do not go on duty in the middle of a story mission. *(experimental)*
- **Button hints** follow the device you last used: keyboard keys on keyboard, controller buttons on controller, the patrol car shop included. *(experimental)*
- **Locker room, armory, uniform shop:** walking, shooting and the weapon wheel are blocked while they are open.
- **Uniform:** you keep your own clothes at the start of a shift. Pick your uniform in the uniform shop.
- **Pursuit:** switching on the lights no longer makes the game stutter.
- **Patrol car shop:** the car's parts are read over several frames, so the short freeze while browsing and buying is gone. *(experimental)*
- **Launcher:** smaller.

### Fixed
- Removing people and cars no longer keeps asking the game about them afterwards, which could crash it.
- **VISE 0.8.0:** officers can be spawned again (uniform shop, backup, suspects, hidden driver) when VISE refuses. Confirmed in-game.
- Backup units no longer arrive as plain vans or riot vans instead of patrol cars.
- Backup no longer appears right beside or inside your car. It starts on the road behind you.
- A backup car with its lights on and a dark light bar gets the full police set of parts. *(not tested yet)*
- "Officer not found" during pursuit backup: the officer is created before it is moved. *(not tested yet)*
- Backup units no longer spawn into occupied spots, and the stutter when their engine starts is gone. *(not tested yet)*
- Map blips of partner, backup and tow truck follow their unit. Going off duty clears the event blip and the patrol car marker, so no blips are left behind. *(not tested yet)*
- Arrest: the weapon is put away before the suspect gives up. Confirmed in-game.
- Arrest: the person is turned 0.5 s before the clip so the animation lines up. *(not tested yet)*
- Weapon attachments mount correctly (by slot ID). Confirmed in-game for Duke 556.
- The floating weapon in the modify view keeps a fixed pose. *(not tested yet)*
- Modify view: reused weapons are visible again, the sky background is gone and the HUD is scaled to 80 %. *(not tested yet)*
- Taser: handed straight into your inventory. The game had refused it to the player through the script, so a hidden NPC copy was removed. *(not tested yet)*
- Officers who should drive a car now do so reliably. *(confirmed in log)*
- Body armour holds while the vest is worn. Confirmed in-game (vital 150/150).

### Known issues
- The first aid kit does not reach the player yet, and its effect (adrenaline, painkillers) is not checked.
- Backup car: the light bar sometimes stays dark while the siren works. Cause still open.
- Roadblocks are not in yet (the game native is waiting for approval).
- Arrest: the grip on the suspect is not finished.
- Modify view: shotgun and VF5 not checked in-game; red dot and compensator never seen in-game.
- Taser for Jason and Lucia not yet confirmed in-game (the officer's taser works).
- Not in yet: screams and laughs as sound, donuts, fences, staggering on foot.

## 1.1.2 – 2026-12-14

- Launcher: the new "Start as Series S" switch (1.1.1) sat behind the buttons and could not be seen. It now has its own
  row under START GAME.

## 1.1.1 – 2026-12-14

- **Launcher: new "Start as Series S" switch on the Play page (LarpCity).** Until now the launcher always started the game
  as a Series X, which is very slow on weaker PCs. Switch it on and START GAME starts it as a Series S (same as
  `series-s.cmd`). The choice is remembered.

## 1.1.0 – 2026-12-14

- The launcher is now a full window with pages: Play, Settings, Controls, Help & log.
- Settings page: switch the HUD, calls, voices, radio chatter and more on or off without opening the game.
- Controls page: pick your own keyboard keys for every action (controller buttons stay as they are).

- **The launcher (now called Leonida Patrol Launcher, `LeonidaPatrolLauncher.exe`) sets up everything:** it also finds LarpCity and VODKA folders, installs VISE 0.5.2 for you when it is
  missing or too old, and sets `tick_hz = 144` so the on-screen display no longer flickers on VODKA.
- **SHOW vise.log** button in the launcher: opens the log file for bug reports.
- **VODKA:** icons and markers now follow the real window size (they sat in the wrong place), and the car shop offers
  both patrol cars on a fresh install.
- **Bicycles are no longer suspects**, and random traffic events are milder and rarer (a driver slows down when you switch
  on your lights).
- **Pull over moved from Alt+E to Alt+R**, because E also gets you out of the car.
- **Emergency lights on the keyboard:** **Q** switches the light bar on and off, **Shift+Q** (a short tap) steps through
  five light patterns. The siren sound is the game's own **G** key. Alt+L and Alt+K are gone. *(experimental)*

## 1.0.0 – 2026-12-12

The first full release: a new interface from top to bottom, a weapon store, a patrol car
shop, your own face in uniform, a short introduction and many fixes.

### Added
- **Introduction for new players:** five small tasks above the map walk you through
  your first shift and tick off while you play. You can start or stop it in the F4
  menu *(not tested yet)*.
- **Controls overview:** every button on one screen, in the locker room and in the F4
  menu. It shows controller or keyboard, whichever you use *(not tested yet)*.
- **Patrol car shop** *(experimental)*: buy a patrol car and change its light
  bar, livery, push bar, cage and paint. Park your own patrol car near the shop
  to change that one.
- **Your own head in uniform** *(experimental)*: on duty you wear the full police
  uniform and keep your own face, hair and beard. The first time an officer has to
  be nearby; after that the uniform is remembered.
- The installer now also installs the small plugin `leonida_native.asi`, which the
  uniform and the weapon store need. Restart the game after installing.
- **Save my position** (F4, Places): writes down where you stand and which way
  you look.
- **Weapon store** *(experimental)* in the locker room: five duty kits by rank, from the
  sidearm kit ($100) to the full kit with shotgun and SMG ($900). Rows stay grey until
  you have the rank. Your weapons are taken away again when you go off duty. The small
  plugin `leonida_native.asi` hands them out.
- **Teleport to station** (F4): jump to any of your stations from anywhere.
- **New call "Gunman: shots fired":** the driver stops, pulls a pistol and shoots. Shooting
  an armed suspect in that fight is justified and does not get you suspended.
- **Armed drivers fire for real** *(experimental)* when the plugin is installed; without
  it they fight with fists.

### Changed
- **New look:** the duty display, the call and the radar are now one patrol
  computer at the top right. Messages are cards at the bottom, short notices sit
  above the map *(not tested yet)*.
- **Locker room, weapon store and shift report** have their own screens instead of
  a plain list and a line of text *(not tested yet)*.
- Distances are shown in feet and miles.
- **F4 menu tidied up:** four pages (duty, settings, places, XP and money) with
  short names. Test entries are hidden until you turn on **Show test menus** in
  the settings.

### Fixed
- Alt+K switched the siren and also saved your look as the uniform. It only does the
  siren now; saving the look is in the F4 settings.
- The F4 menu showed "On duty: OFF" while you were on duty.
- Cars from the patrol car shop: the engine is started for you, which the light
  bar needs, and the shop no longer leaves out or mixes up the roof bar
  *(not tested yet)*.
- Menu clicks were lost after a cold start ("works on the third try"). The first
  click counts now.
- Teleport and the F4 pages worked only while on duty. They work any time now.
- Your partner could pull you out of your own car and then stood around. He rides along
  as a proper group member now *(not tested yet)*.
- Officers no longer attack you when you get into a patrol car, and the police ignore
  you while you are on duty *(not tested yet)*.
- The dispatch message showed only a cut-off red "DISPATC" chip, and the radar covered
  the top of the document card. Both fixed.
- A crash on the loading screen that could happen after an update is gone.
- Animals are no longer picked as suspects on foot.

### Known limits
- **No taser.** The game refuses to hand the Coil Shocker to the player on every route we
  could find (the same happens in vise-menu), so the kits have a pistol, knife, shotgun and
  SMG only. A script taser is planned for a later version.

## 0.9.1 – 2026-12-11

### Changed
- **Radar redesigned:** metal housing, seven-segment displays with unlit ghost
  segments and a soft glow, a lamp that lights when a target is locked, a red
  lamp that blinks for a fast target, and the tag shown as a small plate.
- Accident scenes: the cars stand further apart so trucks no longer clip into
  the other car.

## 0.9.0 – 2026-12-11

### Added
- **Patrol radar** (top right, on duty in a car): dual radar with your speed, the
  speed of the car right ahead and its tag, in mph. A target over 60 mph shows red
  in the FAST window.
- **Random traffic events:** every minute or two a car near you runs red lights,
  speeds or weaves through traffic. A yellow marker follows it; pull it over for a
  justified stop (+XP, the right offence on the ticket).
- **Personalities:** drivers and people on foot answer differently (polite,
  annoyed, panicked, cocky, tired, chatty, drunk). Honest people repeat their story,
  liars change it.
- **People run:** a shoplifter or other guilty person on foot can bolt. They show
  warning signs first (nervous, looking around) and flee when the stress gets too
  high; catch them within 3 m or lose them.
- **Armed drivers** *(experimental)*: some get out after the stop and fight with
  fists or run. No shots are fired.
- **Gun pointed at someone:** they get scared and may raise their hands. A command
  button (X, Alt+G) shouts "Show me your hands", "Step out of the vehicle" and "Don't move".
- **Every call in the test list:** F4 page "test every call".
- New officer voice clips for the commands and the accident call.

### Changed
- People now leave a car through the door instead of teleporting out.
- Fleeing drivers push harder through traffic.
- Accident scenes: cars stand closer together and drivers walk out.
- The patrol car from the locker room is placed lower (no more floating).
- The stop key works again at buses and trucks.

## 0.8.0 – 2026-12-11

### Added
- **Reputation** (0–100, shown as REP in the HUD): clean arrests, backed
  tickets, polite stops and won pursuits raise it; wrongful arrests, contested
  tickets, letting criminals go, lost court cases and use of force lower it.
  High reputation brings more serious calls. Low reputation keeps you on minor
  calls, Internal Affairs warns you, and below 10 you are suspended.
- **Evidence in court:** when a prisoner is booked, every charge needs its
  proof: breath test for DUI, ID check for a warrant, plate check for a stolen
  car, search or frisk for drugs. Nothing proven means the case is dismissed
  (−40 XP), everything proven earns a bonus.
- **Shift report** when you go off duty: time, arrests, tickets, warnings,
  pursuits, court cases, mistakes, XP, pay and reputation change.
- **GPS route to calls:** a call across the map sets a waypoint, so the
  minimap shows the route line. It is cleared when you arrive or the call ends
  (a waypoint you set yourself in the meantime stays).
- **XP and money page** in the F4 menu ("Leonida Patrol: XP and money"): give
  or take 100 / 1000 XP and $100 / $1000, or reset either to zero.
- **Refuel patrol cars** ($25): the game's pumps do not take police cars, so at
  a gas station your patrol car shows a REFUEL prompt when you stand next to it.
- **Backup** *(experimental)* (Alt+B or F4): a patrol unit drives to you with
  lights on, joins a pursuit, and clears when the call is done.
- **Your partner works with you:** runs the plate at a stop, gets out and
  covers the car, and talks on the radio during a pursuit.
- **Radio traffic:** other units and dispatch talk now and then; F4 page
  "Leonida Patrol: radio" sends 10-4, Code 4, 10-8 or asks for your status
  (Code 4 also sends backup home).
- **Locker room: Repair patrol car** ($100): fixes the patrol car you drove
  last (within 60 m), otherwise the nearest police car.

### Added
- **More kinds of calls:** armed robbery suspect, road rage, street racing, gas station drive-off
  (by car), and a man with a gun, drug activity and trespassing (on foot). Some come with a
  dispatch update that the suspect is armed; a frisk or search can find the weapon.

- **Launcher window:** `LeonidaPatrolInstaller.exe` (from the release page) installs, updates and removes the mod,
  finds your VISE folder by itself and can start the game.
- **Partner combat test** *(experimental)*: F4 entry "Experiment: partner engages the suspect (5 s)" sends your
  partner at the suspect for five seconds. Never automatic; suspects still do not shoot.

### Changed
- **New logo** ("Neon Leonida Patrol Skyline") in the README, the launcher window and the program icon.
- **Ask for ID goes over the radio:** you call the check in (10-29), dispatch answers by voice
  with random wording: clear, active warrant, or invalid license. The warrant no longer
  shows on the license card.
- **Radio chatter is spoken** by other units and dispatch, not only shown as text.
- **Emergency lights in stages:** one button (Alt+K / hold D-pad Down) steps through
  lights only, lights and siren, and off. L3 keeps the game's behaviour.

### Fixed
- Stops are more reliable: stopped drivers stay put, fleeing drivers keep fleeing, and released cars drive on again.
- During a stop the driver-check message lost letters (too much drawn at once); the text is shorter now.
- Dogs are no longer picked as suspects on foot.
- Map markers from older mod versions stayed in the world after an update;
  they are now removed when the mod loads.
- Animals (birds on roofs and the like) are no longer picked as suspects on foot.
- Suspects on foot are now found at the reported place, not wherever you
  happen to arrive from.

## 0.7.0 – 2026-12-11

### Added
- **Calls on foot:** shoplifting, public intoxication, disturbance and
  suspicious person. The suspect is a pedestrian marked in red; walk up and
  they stop for you. Ask for ID, ask questions, breathalyzer, frisk, then ticket,
  arrest or let them go. Some wave you off the first time.
- **New tickets on foot:** public intoxication, disorderly conduct, petty theft,
  drug paraphernalia, loitering.
- **Calls change on the way:** dispatch passes on new reports while you look
  for the suspect ("the stolen car was used in a robbery", "the driver looked
  drunk"), and the suspect's record or behaviour changes with them.
- **Dispatch follows the suspect car** while you look for it: heading, area and
  speed every 15 s.
- **Time of day matters:** drunk drivers and public intoxication mostly at
  night, shoplifting mostly by day.
- Calls happen at fitting places: shoplifting at shops and gas stations, drunk
  people at bars.
- Test calls for the new calls on foot.
- **Light bar stays on when you get out alone** *(experimental)*: a hidden
  officer keeps the driver seat warm and leaves when you walk back to the car.
- **Locker room:** on duty the station door says LOCKER ROOM and opens a menu:
  body armour, first aid kit, ammo, full restock, a patrol car, or go off duty.
  You pay with **duty pay**, earned with every XP (shown in the HUD; you start
  with $500). Mistakes cost money too. The patrol car is the nearest parked
  police car, marked on the map, or a new one brought around behind you
  *(experimental)*. Weapons can't be handed out by a script: use vise-menu
  loadouts.

### Changed
- The free "Restock at the station" is now the locker room (going on duty
  still gives you a full kit for free).

### Fixed
- The "can't aim" symbol on people on duty: the "everyone ignores you" setting
  from 0.5.0 is off again (officers are kept calm another way).

## 0.6.0 – 2026-12-11

### Added
- **Your work survives mod updates.** A running traffic stop, your prisoners,
  your patrol partner and the call you are driving to are kept when the script
  reloads (a new version is installed while the game runs).
- **Test calls** (F4 → *Leonida Patrol: test calls*): start a call right away
  with a chosen suspect: runs at once, floors it at the stop, ignores you until
  the siren, cooperative, pursuit, wanted fugitive, or a call across the map.
- **Four new calls:** reckless driver, hit and run, suspended license, expired
  registration.
- Calls now come up with different frequency (traffic violations most often,
  pursuits least).

### Changed
- Dispatch calls are now plain data in `scripts/lib/leonida_patrol_calls.luau`:
  new calls can be added there without touching the code.
- Losing a rank now says **Demotion** instead of "Promotion".

### Fixed
- A call without its own radio clip no longer switches the dispatch voice off
  for the rest of the session.

## 0.5.0 – 2026-12-11

### Added
- **Calls across the map:** dispatch sends you to a real place (shop, gas
  station, bar, bank) 300 m – 1.5 km away. A yellow marker shows the way on the
  map and on screen; the suspect is found when you get there.
- **Suspects behave differently:** some run as soon as they see your lights,
  some pull over and then floor it when you walk up, some ignore you until the
  siren is on, most comply.
- **Dispatch updates during a chase:** heading, area and speed every 15 s.
- **Use of force:** shooting a suspect or prisoner without cause brings
  Internal Affairs, −500 XP and a 5-minute suspension from duty. A fleeing
  suspect with a warrant is only reviewed (−100 XP).
- Officers near you no longer react to your drawn gun while you are on duty
  *(experimental)*.

### Fixed
- Suspects can be targeted again (the "can't aim" symbol on suspects).
- Pursuits no longer end after 3 seconds when the fleeing car is slow to start.
- Talking to drivers of tall trucks: the car's distance counts too, and a stuck
  talk menu is reset by the stop key.

## 0.4.0 – 2026-12-11

### Added
- **Patrol partner** *(experimental)*: walk up to an officer, talk (TALK
  prompt or D-pad Left) and ask them to ride with you. They follow you, get in
  your car, wait on command and can be dismissed.
- **New HUD "call first":** the active call as headline, status chips (ON DUTY,
  PURSUIT, CALL WAITING), the next step with controller buttons, messages in the
  lower third that fade in and out.
- **Prisoners** stay in the car and are walked to the station door when you
  arrive *(experimental)*.
- The light bar can stay on while you are out of the car if your partner takes
  the wheel *(experimental)*.

### Changed
- The mod is split into several files under `scripts/lib/`
  (`leonida_patrol_*.luau`); the installer copies them.
- The stop key (D-pad Left / Alt+E) opens the talk menu within 6 m of a stopped
  driver, also for tall trucks.

## 0.3.0 – 2026-12-11

### Added
- **Dispatch voice:** calls are read out over the radio with the area, and
  dispatch asks for a free unit (F4 toggle *Dispatch voice*).
- **Officer radio:** your officer answers with Florida Highway Patrol codes
  (10-8, 10-7, 10-51, 10-50 with area and tag, 10-31, 10-15, 10-98).
- **Traffic stops:** generated plates, license status, priors, warrants,
  registration, insurance and blood alcohol. Run the plate, ask questions,
  breathalyzer, frisk. Ten citation offences with fines; XP rewards checks that
  back the decision.
- **Document cards:** the driver's license (or ID card) and the vehicle
  registration appear top right during a stop.
- **Light bar and siren:** L3 once = lights only, twice = lights and siren, like
  the game's own button.
- **Order out of the vehicle:** the driver stays out and gets back in when
  released.
- **Installer:** `Install.cmd` finds any VISE install, copies the mod and sets
  `vise.ini`.

### Changed
- The uniform survives script reloads and comes off on a new game.

## 0.2.0

- Station icons, map markers named after the nearest impound, callouts,
  pursuits, prisoners and transport, XP and ranks, uniform on duty, duty kit.
