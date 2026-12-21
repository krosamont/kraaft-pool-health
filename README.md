# Santé des pools — test technique Analytics Engineer (Kraaft)

Chaque lundi, l'équipe CS veut savoir quels clients décrochent. Ce repo construit la table
`pool_health_weekly` : **1 ligne par pool et par semaine**, avec la part des utilisateurs du pool
qui ont ouvert l'accueil de l'app (`view-home`) et la couleur qui en découle (vert ≥ 80 %,
orange ≥ 50 %, rouge sinon).

```
API events ─┐                                   dbt
            ├─ dlt (Python) ─► raw_* ─► stg_* ─► int_* ─► pool_health_weekly ─► Metabase
3 CSV ──────┘
```

- Le raisonnement, les pièges trouvés dans les données et les choix : [NOTE_EXPLICATIVE.md](NOTE_EXPLICATIVE.md)
- Le message à l'équipe CS : [MESSAGE_CS.md](MESSAGE_CS.md)

## Lancer le pipeline

Prérequis : Python 3.12, `make`, et pour BigQuery `gcloud auth application-default login`
avec le compte Google qui a accès à `kraaft-hiring-sandbox`.

```bash
cp .env.example .env     # renseigner KRAAFT_API_TOKEN et KRAAFT_DATASET
make setup               # venv + dépendances + paquets dbt
make run                 # ingestion (incrémentale) puis dbt build (modèles + tests)
make reset               # tout rejouer de zéro : tables brutes supprimées et rechargées
```

`make run` est la commande du lundi : elle ne redemande à l'API que les events créés ou modifiés
depuis le dernier chargement, recharge les 3 CSV, puis reconstruit et teste les modèles.
Comptez environ 3 minutes pour un chargement complet (l'API limite le débit), quelques secondes ensuite.

**Sans BigQuery** : mettre `KRAAFT_DESTINATION=duckdb` et `KRAAFT_DATASET=kraaft_local` dans `.env`.
Les mêmes commandes font tourner tout le pipeline dans un fichier `local.duckdb`.

## Ce que contient le repo

| Chemin | Rôle |
|---|---|
| `ingestion/pipeline.py` | dlt : API events (append incrémental sur `updatedAt`) + 3 CSV (remplacement), tout en texte brut |
| `dbt/models/staging` | 1 modèle par source : dédoublonnage, dates, noms d'events, `null` littéraux |
| `dbt/models/intermediate` | semaines complètes, membres du pool par semaine (dénominateur), semaines actives par user (numérateur) |
| `dbt/models/marts/pool_health_weekly.sql` | la table du CS |
| `dbt/macros` | la règle de couleur (`health_status`) et les 4 fonctions qui diffèrent entre BigQuery et DuckDB |

Dans Metabase, la vue du lundi est `pool_health_weekly` filtrée sur `is_latest_week = true`,
triée par `active_rate`. Les colonnes sont décrites dans `dbt/models/marts/_marts.yml`.

## Ce qu'il faut savoir

**Pourquoi dlt.** L'API cumule les cas qu'un client HTTP écrit à la main gère mal : pagination par
curseur, 429 avec `Retry-After`, 503 intermittents, chargement incrémental avec état, champ qui change
de nom en cours de route. dlt les couvre en une cinquantaine de lignes, et c'est l'outil de l'équipe.

**Les données brutes restent brutes.** Tout est chargé en texte, doublons compris ; le nettoyage est
dans dbt, où il est lisible et testé. Les events sont en *append* et non en *merge* : le merge de dlt
sur BigQuery passe par un dataset de staging, et le brief n'autorise qu'un seul dataset.

**Les pièges des sources** (détail dans la note) : pages de l'API qui se chevauchent (585 doublons),
`occuredAt` renommé `occurredAt` le 24/08, trois formats de date, `view-home` écrit de trois façons,
events qui arrivent jusqu'à 27 jours après l'action, 40 users en double, lignes d'adhésion en double,
`null` écrits en toutes lettres, un pool référencé mais absent, deux pools du même nom, des comptes Kraaft
internes dans un pool client.

**Les choix métier**, tous discutables et tous à un seul endroit dans le code :

| Question | Choix |
|---|---|
| Qu'est-ce qu'une semaine ? | Lundi → dimanche, heure de Paris. Seules les semaines complètes sont scorées. |
| Qui est « utilisateur du pool » ? | Adhésion ouverte et compte non supprimé au dimanche soir. Tous les rôles. |
| Qui est exclu ? | Les comptes `@kraaft.co`, le pool `kraaft-demo`, les pools archivés. |
| Qui est « actif » ? | Au moins un `view-home` dans la semaine. |
| Seuils | Inclus : 80 % pile = vert, 50 % pile = orange. |
| User dans plusieurs pools | Les events n'ont pas de pool : il compte comme actif dans chacun de ses pools. |

**Limites connues.**
- Le score de la dernière semaine est provisoire : environ 3 % des `view-home` d'une semaine arrivent
  après le lundi suivant (appareils hors ligne). Il est recalculé à chaque run.
- Sur un pool de 6 utilisateurs, une personne pèse 17 points : la couleur change vite.
- Août met presque tout le monde au rouge (congés). La règle ne distingue pas un creux saisonnier d'un décrochage.
- 3 adhésions pointent vers un pool absent de `pools.csv` et 19 events vers des users absents de
  `users.csv` : ignorés, et signalés par un test dbt en avertissement.

## État du rendu

- [x] Pipeline complet, rejouable, validé de bout en bout en local sur DuckDB (8 modèles, 32 tests de données, 1 test unitaire : tout passe, avec 2 avertissements attendus)
- [x] Modèles dbt validés sur BigQuery dans un projet personnel : tout passe, et la table est identique à la version locale (432 lignes, 0 écart)
- [ ] Exécution dans `kraaft-hiring-sandbox` : *en attente de l'accès au projet*. L'ingestion dlt vers BigQuery n'a pas encore tourné (le projet de test, sans facturation, refuse les écritures dont dlt a besoin)
- [ ] Repo GitHub privé partagé avec Cédric, Maxime, Nathan et Marc

**Ce que je ferais ensuite** : un indicateur de tendance sur 4 semaines pour séparer « rouge depuis toujours »
de « en train de décrocher » ; un test de fraîcheur sur les events ; une orchestration (un job planifié le lundi
à 6 h) ; passer `stg_events` en incrémental quand le volume le justifiera.

## Temps passé et usage de l'IA

- Temps passé : *à compléter*
- IA : *à compléter* — ce brouillon a été construit avec Claude Code (exploration des données, pipeline dlt,
  modèles dbt, rédaction), les choix métier et la relecture restent à valider par moi.
