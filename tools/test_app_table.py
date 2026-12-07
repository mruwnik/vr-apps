import app_table
import hub


# An app.json added or changed without rerunning tools/app_table.py leaves README's table stale.
def test_readme_table_matches_the_catalog():
    readme = app_table.README.read_text()
    assert app_table.render(readme, hub.catalog()) == readme
