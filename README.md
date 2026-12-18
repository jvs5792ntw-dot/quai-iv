# Quai IV

Lanceur iPhone dédié à Grand Theft Auto IV, dérivé de BCD 0.1.1014. Le jeu est fourni par le joueur. Le décor du quai et l’icône du pont sont originaux.

## Sur iPhone

1. Dans la rubrique **Actions** de ce dépôt, ouvre **Quai IV · IPA iPhone**, puis la compilation. À la fin d’une exécution réussie, télécharge **Quai-IV-iPhone** dans **Artifacts**. Décompresse le ZIP dans Fichiers pour obtenir `Quai-IV.ipa`.
2. Signe et installe l’IPA avec une méthode compatible avec ton appareil. Comme BCD, Quai IV nécessite le JIT et les autorisations mémoire appropriées. Ouvre **Réglages → Configurer le JIT** dans le lanceur. La compilation produit une IPA non signée pour ton identité Apple.
3. Ouvre **Importer GAME** et choisis l’installation PC complète dans Fichiers. Tu peux également glisser le dossier sur le lanceur. Pour copier manuellement, ouvre l’app une fois et dépose les fichiers dans **Sur mon iPhone → Quai IV → GAME**. Garde `GTAIV.exe`, `common/data`, `pc` et le lanceur de ton édition ensemble. Les dossiers intermédiaires sont acceptés. L’import peut nécessiter une seconde copie locale pendant le transfert.
4. Choisis un profil et touche **Jouer**. Les réglages indépendants proposent 540p, 720p ou 1080p et des cibles de 24, 30 ou 60 images/s. Le profil initial est 720p / 30. Les performances, les composants Windows et la connexion Rockstar ou Steam dépendent de l’appareil et de l’édition du jeu. Le lanceur privilégie `PlayGTAIV.exe`, puis `LaunchGTAIV.exe`, puis `GTAIV.exe`.

## Construction et provenance

La compilation utilise la source publique correspondant exactement au ZIP fourni, au commit `aacc5d9f0db168c7fd6a2c311c9ba3230dac2d2f`. Le workflow vérifie aussi l’empreinte du paquet BCD fourni avant de reprendre ses ressources Windows. Xcode recompile l’exécutable iOS et incorpore l’interface dans l’application principale. Les auxiliaires pour le JIT et la mémoire, le rendu Direct3D 9, Wine, FEX et les mentions de licence sont conservés. Les modules de compatibilité LÖVE, Madeira D3D12 pour Windows, les options Direct3D 8/DirectDraw dédiées et les tests graphiques D3D12 sélectionnés sont exclus de l’IPA.

`Launcher/` contient les nouveaux écrans et l’import. `tools/apply.py` raccorde le lanceur à la fonction de lancement du projet amont. `Tests/` vérifie la détection du jeu sur macOS. Le workflow utilise un runner macOS standard du compte GitHub. Il crée un artefact privé dans ce dépôt.

Includes work from BCD by thebcd69 (https://github.com/thebcd69/bcd-games). Modifications Quai IV du 18 décembre 2026. Voir `COPYING`, `LICENSE-BCD.md`, `LICENSE-EXCEPTION.md` et les notices du projet amont.
