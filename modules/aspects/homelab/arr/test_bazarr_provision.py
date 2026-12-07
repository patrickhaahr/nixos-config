import json
import unittest

import bazarr_provision

DECLARED = {"name": "English and Danish", "languages": ["en", "da"]}
DECLARED_ITEMS = bazarr_provision.profile_items(["en", "da"])


def profile(profile_id, name, items, cutoff=None):
    return {
        "profileId": profile_id,
        "name": name,
        "cutoff": cutoff,
        "items": items,
        "mustContain": ["x"],
        "mustNotContain": [],
        "originalFormat": None,
        "tag": "anime",
    }


def existing(profiles=(), enabled=(), defaults=("", "")):
    return {
        "settings": {"general": dict(zip(bazarr_provision.DEFAULT_PROFILES, defaults))},
        "languages": [{"code2": code, "enabled": code in enabled} for code in ("da", "en", "fr")],
        "profiles": list(profiles),
    }


def posted_profiles(form):
    [value] = [value for key, value in form if key == "languages-profiles"]
    return json.loads(value)


class Profile(unittest.TestCase):
    def test_creates_the_profile_after_the_highest_id_and_posts_every_other_profile_unchanged(self):
        others = [profile(4, "French", [{"id": 1, "language": "fr"}]), profile(2, "Any", [])]
        profile_id, profiles = bazarr_provision.converge_profile(DECLARED, others)
        self.assertEqual(profile_id, 5)
        self.assertEqual(profiles[:2], others)
        self.assertEqual(profiles[2], {
            "profileId": 5,
            "name": "English and Danish",
            "cutoff": None,
            "items": [
                {"id": 1, "language": "en", "audio_exclude": "False", "audio_only_include": "False", "hi": "False", "forced": "False"},
                {"id": 2, "language": "da", "audio_exclude": "False", "audio_only_include": "False", "hi": "False", "forced": "False"},
            ],
            "mustContain": [],
            "mustNotContain": [],
            "originalFormat": False,
            "tag": None,
        })

    def test_finds_the_profile_by_name_regardless_of_case_and_leaves_it_alone_when_it_matches(self):
        found = profile(3, "english and danish", [{**item, "id": item["id"] + 6} for item in DECLARED_ITEMS])
        self.assertEqual(bazarr_provision.converge_profile(DECLARED, [found]), (3, None))

    def test_resets_edited_items_and_keeps_the_rest_of_the_profile(self):
        edited = profile(3, "English and Danish", [{**DECLARED_ITEMS[0], "hi": "True"}], cutoff=1)
        lost = profile(3, "English and Danish", [{"id": 7, "language": "fr"}], cutoff=7)
        [replaced] = bazarr_provision.converge_profile(DECLARED, [edited])[1]
        self.assertEqual(replaced, {**edited, "items": DECLARED_ITEMS})
        self.assertIsNone(bazarr_provision.converge_profile(DECLARED, [lost])[1][0]["cutoff"])

    def test_refuses_to_guess_between_profiles_of_that_name(self):
        twins = [profile(1, "English and Danish", []), profile(2, "ENGLISH AND DANISH", [])]
        with self.assertRaisesRegex(bazarr_provision.Invalid, "2 language profiles"):
            bazarr_provision.converge_profile(DECLARED, twins)


class Settings(unittest.TestCase):
    def test_first_run_enables_the_languages_creates_the_profile_and_makes_it_the_default(self):
        profile_id, form = bazarr_provision.settings_form(DECLARED, existing(enabled={"fr"}))
        self.assertEqual(profile_id, 1)
        self.assertEqual([(key, value) for key, value in form if key != "languages-profiles"], [
            ("languages-enabled", "da"),
            ("languages-enabled", "en"),
            ("languages-enabled", "fr"),
            ("settings-general-serie_default_profile", "1"),
            ("settings-general-movie_default_profile", "1"),
        ])
        self.assertEqual([item["name"] for item in posted_profiles(form)], ["English and Danish"])

    def test_converged_state_posts_nothing(self):
        state = existing([profile(2, "English and Danish", DECLARED_ITEMS)], enabled={"en", "da"}, defaults=(2, 2))
        self.assertEqual(bazarr_provision.settings_form(DECLARED, state), (2, []))

    def test_resets_only_a_changed_default(self):
        state = existing([profile(2, "English and Danish", DECLARED_ITEMS)], enabled={"en", "da"}, defaults=(2, 9))
        self.assertEqual(bazarr_provision.settings_form(DECLARED, state)[1], [("settings-general-movie_default_profile", "2")])


class Libraries(unittest.TestCase):
    libraries = [
        {"id": "a1", "name": "Shows", "type": "tvshows"},
        {"id": "b2", "name": "Films", "type": "movies"},
        {"id": "c3", "name": "Anime", "type": "tvshows"},
    ]

    def test_selects_libraries_by_type_with_their_names(self):
        form, unresolved = bazarr_provision.library_form(self.libraries, {})
        self.assertEqual(unresolved, [])
        self.assertEqual(form, [
            ("settings-jellyfin-series_library_ids", "a1"),
            ("settings-jellyfin-series_library_ids", "c3"),
            ("settings-jellyfin-series_library", "Shows"),
            ("settings-jellyfin-series_library", "Anime"),
            ("settings-jellyfin-movie_library_ids", "b2"),
            ("settings-jellyfin-movie_library", "Films"),
        ])

    def test_posts_nothing_when_the_stored_selection_matches(self):
        stored = {"series_library_ids": ["a1", "c3"], "series_library": ["Shows", "Anime"], "movie_library_ids": ["b2"], "movie_library": ["Films"]}
        self.assertEqual(bazarr_provision.library_form(self.libraries, stored), ([], []))

    def test_keeps_stored_ids_when_jellyfin_lists_nothing(self):
        stored = {"series_library_ids": ["a1"], "movie_library_ids": ["b2"]}
        self.assertEqual(bazarr_provision.library_form([], stored), ([], []))

    def test_treats_a_type_with_an_id_less_library_as_unlisted(self):
        idless = [{"id": "", "name": "Shows", "type": "tvshows"}, {"id": "", "name": "Films", "type": "movies"}]
        self.assertEqual(bazarr_provision.library_form(idless, {"series_library_ids": ["a1"], "movie_library_ids": ["b2"]}), ([], []))
        partly = [{"id": "a1", "name": "Shows", "type": "tvshows"}, {"id": "", "name": "Anime", "type": "tvshows"}]
        self.assertEqual(bazarr_provision.library_form(partly, {}), ([], ["tvshows", "movies"]))

    def test_reports_a_type_with_neither_a_listed_nor_a_stored_library(self):
        form, unresolved = bazarr_provision.library_form([], {"series_library_ids": ["a1"], "movie_library_ids": []})
        self.assertEqual((form, unresolved), ([], ["movies"]))


class Assignments(unittest.TestCase):
    def test_assigns_the_profile_only_to_titles_without_one(self):
        titles = [{"sonarrSeriesId": 1, "profileId": None}, {"sonarrSeriesId": 2, "profileId": 7}, {"sonarrSeriesId": 3}]
        self.assertEqual(bazarr_provision.assignments(4, titles, "sonarrSeriesId", "seriesid"), [
            ("seriesid", "1"),
            ("profileid", "4"),
            ("seriesid", "3"),
            ("profileid", "4"),
        ])


if __name__ == "__main__":
    unittest.main()
