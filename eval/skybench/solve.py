"""Steps that solve a task, from the benchmark's own answer key. Only to prove that our driver can do it; no agent ever sees this."""
import json, runpy, sys
bench, challenge, seed = sys.argv[1], sys.argv[2], int(sys.argv[3])
data, a = runpy.run_path(f"{bench}/challenges/{challenge}/rules.py")["make"](seed)
if len(sys.argv) > 4: a = {"empty": True}  # saves the form as it is, which has to be worth nothing
if challenge == "jump-desk":
    steps = [["click", "Booking"]] + [["set", label, a[key]] for label, key in (("Jump code", "jump"), ("Number of people", "people"), ("Customer name", "name"),
        ("Email", "email"), ("Phone", "phone"), ("Note for the instructor", "note")) if key in a] + [["click", "Save draft"]]
    sys.exit(print(json.dumps(steps)))
if "empty" in a: sys.exit(print(json.dumps([["click", "Application"], ["scroll", "Save draft"], ["click", "Save draft"]])))
year, month, day = a["start_date"].split("-")
steps = [["click", "Application"]] + [["set", label, a[key]] for label, key in (
    ("First name", "first_name"), ("Last name", "last_name"), ("Email", "email"), ("Phone", "phone"), ("City", "city"),
    ("Current job title", "job_title"), ("Current employer", "employer"), ("Year you started your current job", "job_start_year"),
    ("Total years of full-time work Up to January 2027. Leave out part-time jobs.", "years_full_time"), ("Highest level of education", "degree"), ("Where you earned it", "school"))]
steps += [["scroll", "Save draft"]] + [["click", s] for s in a["skills"].split(", ")] + [["click", a["relocate"]]]
steps += [["set", "Month Earliest start date", month], ["set", "Day Earliest start date", day], ["set", "Year Earliest start date", year], ["click", "Save draft"]]
print(json.dumps(steps))
