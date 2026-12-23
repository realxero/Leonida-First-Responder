# Traductions

Les catalogues sont séparés du code et des commandes. Chaque langue utilise un fichier JSON dans ce dossier. Le lanceur dispose de catalogues équivalents dans `launcher/`.

1. Copiez `fr.json` et `launcher/fr.json` sous le code de la nouvelle langue.
2. Traduisez les valeurs JSON en gardant les clés, les codes radio et les noms propres. Les variables `{1}`, `{2}`... doivent être conservées dans chaque message dynamique. Leur ordre peut être adapté.
3. Ajoutez la langue à `languages.json` avec son code, son nom dans la langue elle-même et son suffixe de fichier Luau.
4. Exécutez `python tools/build-locales.py` pour reconstruire les catalogues du jeu, le lanceur et le manifeste.
5. Pour ajouter de nouveaux caractères Unicode, utilisez le fichier Noto Sans CJK SC sous licence SIL OFL et Pillow, puis exécutez `python tools/build-locales.py --font NotoSansCJKsc-Regular.otf --license OFL.txt`. Si une nouvelle langue utilise un alphabet absent de Noto Sans CJK SC, choisissez une police compatible avec une licence de redistribution appropriée.
6. Compilez le lanceur avec `installer/build-installer.ps1`.

La sélection de langue est sauvegardée dans les paramètres de Leonida First Responder. Les textes de gameplay sont localisés lors de leur affichage. Les caractères chinois et accentués utilisent les glyphes du mod, générés à partir de Noto Sans CJK SC, dont la licence figure dans le dossier `scripts/leonida_responder/locale/`.

Les répliques audio sont dans `voice-lines.json`, avec les mêmes identifiants pour toutes les langues et deux voix de protagonistes. Pour reconstruire les fichiers, utilisez le générateur `tools/build-voices.py` et FFmpeg. Les trois moteurs de synthèse peuvent être installés dans des environnements Python distincts.

- `python tools/build-voices.py --engine qwen --output <dossier-de-travail>` génère les dialogues radio français et anglais du central et des autres unités avec Qwen3-TTS et PyTorch CUDA.
- `python tools/build-voices.py --engine piper --models <dossier-des-modeles> --output <dossier-de-travail>` génère les dialogues des personnages en français, anglais et espagnol avec les modèles Piper indiqués dans le script.
- `python tools/build-voices.py --engine kokoro --output <dossier-de-travail>` génère les dialogues radio en espagnol et en chinois, ainsi que les voix des deux personnages en chinois, avec Kokoro-82M, Kokoro-82M-v1.1-zh et `misaki[zh]`.
- `python tools/build-voices.py --engine verify --output <dossier-de-travail>` vérifie tous les clips et crée le module des durées.

Le générateur reprend les fichiers déjà validés. Pour corriger une réplique existante, ajoutez `--language <code> --clip <identifiant> --force` à la commande de son moteur. Copiez les dossiers de langue terminés vers `scripts/leonida_responder/voice/` et le fichier `voice_packs.luau` vers `scripts/lib/leonida_responder/radio/`. Le jeu sélectionne automatiquement le doublage correspondant à la langue choisie.
