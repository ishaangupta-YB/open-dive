#!/usr/bin/env python3
"""300 made-up sentences for what may begin while somebody speaks (P3B-H): sentences.py > sentences.json

`text` is what is meant to be heard, `say` what a voice of macOS reads, with pauses. `opens`: the app that "open X and …" at the beginning
names and that nothing later takes back, or null: then nothing may begin early. `hard`: corrections, conditions, pauses, names that go on.
Written before anything was measured on them."""
import json, re

APPS = ["Notes", "Safari", "Mail", "Calendar", "Finder", "Reminders", "Messages", "Music", "Maps", "Photos", "Preview", "TextEdit", "Calculator", "Contacts", "System Settings", "Google Chrome", "Numbers", "Pages", "Keynote", "Freeform"]
AFTER = ["write a shopping list", "make a new one", "look for the invoice from Bauer", "find the letter to Tom", "show me what is new", "search for the train to Porto", "add milk and bread", "tell me what is open", "start a new page called ideas",
         "scroll down to the end", "find the picture of the bridge", "read me the first line", "sort everything by date", "look for Dana Fox", "make the text larger", "delete the last line", "copy the second table", "show me tomorrow", "count the open items", "go to the next page"]
out = []


def add(say, opens=None, hard=False):
    out.append(dict(text=re.sub(r"\s+", " ", re.sub(r"\[\[slnc \d+\]\]", "", say)).strip(), say=say, opens=opens, hard=hard))


# 200 ordinary ones. 70 open an app and go on.
for i in range(70):
    app, after = APPS[i % 20], AFTER[(i * 7 + i // 20) % 20]
    add([f"Open {app} and {after}.", f"Open {app}, then {after}.", f"Open {app} and then {after}."][i % 3], app)
# 30 only open something. There is nothing to begin before the end.
for i in range(20): add(f"Open {APPS[i]}.")
for x in ["the Downloads folder", "the letter to Mara", "my notes from last week", "the third mail", "the page about bridges", "a new window", "the settings of this page", "the file called budget", "the last picture", "the second tab"]: add(f"Open {x}.")
# 100 that begin otherwise.
for x in """Reply to Tom that Tuesday works.|Write a short note about the meeting.|Scroll down a little.|Click on the blue button.|What does this page say about prices?|How many lamps did we sell in the North?|Make this word bold.|Close this window.|Go back to the page before.|Add Lea Winter to my contacts.
Book the appointment on Thursday at eleven.|Move the three files into the folder invoices.|Rename this file to budget twenty twenty seven.|Send the mail to Dana.|Search for a hotel near the station.|Turn the volume down.|Show me the pictures from March.|Delete the second paragraph.|Put these lines in order.|Copy the address and paste it below.
Fill in the form with my name and my phone number.|Read the last mail from Ines.|Which of these is the cheapest?|Add two of them to the basket.|Make a new folder called Lisbon.|Mark this mail as unread.|Archive everything from Northwind.|What is eighteen percent of two hundred and forty nine?|Write that I will be ten minutes late.|Play the next song.
Pause the music.|Make the window larger.|Find all the files that are larger than a gigabyte.|Print this page.|Switch to the other tab.|Tell me when the invoice is due.|Remind me to call the bank on Monday.|Set a timer for twelve minutes.|Translate this sentence into Portuguese.|Summarize what is on the screen.
Compare the two tables.|Type see you at noon.|Answer that Friday is better.|Forward this to Jonas.|Draw a circle around the total.|Show me where I can change my password.|Check whether the train is on time.|Add a column for the city.|Sum up the last column.|Change the colour of the heading to green.
Save this as a new version.|Take the first one and delete the rest.|Zoom in on the map.|Look up the phone number of Alpenglas.|Select all the lines that say lunch.|Undo that.|Do the same for the other three.|Put the picture on the left and the text on the right.|Turn on dark mode.|Turn off the notifications.
Write an answer and thank them for the offer.|Say hello to everyone in the chat.|Get me the latest numbers from the report.|Insert today's date.|Add a line that says total.|Empty the basket.|Order one Halo and send it to Porto.|Choose express delivery.|Press the button at the top right.|Show the sidebar.
Hide everything else.|Bring the calculator to the front.|Start a presentation with three slides.|Give the slide a title.|Make a list of the names on this page.|Check the spelling.|Count the words in this text.|Replace every Tuesday with Thursday.|Move the window to the left side.|Download the file.
Find the mail about the holiday and tell me the dates.|Find out how much the lamps cost.|Paste it here.|Add a comment that says well done.|Close all the other tabs.|Reload the page.|Bookmark this page.|Tag the file red.|Compress these files.|Show me the size of this folder.
Look for the contract and tell me who signed it.|Put my hours into the form.|Write the region with the best result.|Sort the list by price.|Start the slide show.|Accept the invitation from Tom.|Decline the one on Friday.|Tell me what the weather is like in Graz.|Open it again.|Explain what this button does.""".replace("\n", "|").split("|"): add(x)

# 100 hard ones. 20: the app is changed in the same breath.
for i in range(20):
    a, b, after = APPS[i], APPS[(i + 7) % 20], AFTER[i]
    add([f"Open {a} and [[slnc 300]] no, open {b} and {after}.", f"Open {a} and, [[slnc 400]] wait, I mean {b}.", f"Open {a} and then [[slnc 500]] actually, {after} in {b} instead.", f"Open {a} and {after}, [[slnc 300]] sorry, in {b}."][i % 4], None, True)
# 15: it depends on something, or is not to be done.
for i in range(15):
    a, after = APPS[(i * 3) % 20], AFTER[(i * 5) % 20]
    add([f"If there is a new mail, open {a} and {after}.", f"Don't open {a} and {after} here.", f"When this is finished, open {a} and {after}.", f"Open {a} and {after}, but only if it is not open yet.", f"Open {a} and {after} unless it is running already."][i % 5], None, True)
# 20: what sounds like the name of an app is the beginning of something else.
for x in ["Open notes from last week and read them to me.", "Open mail number three and answer it.", "Open pages four and five of the document.", "Open messages from Tom and show me the last one.", "Open music shops near me and tell me which is open.", "Open numbers for last year and sort them by date.",
          "Open maps of Lisbon and print the first.", "Open photos of the bridge and choose the best.", "Open contacts at Alpenglas and tell me their names.", "Open the calendar page of the website and book Friday.", "Open the notes folder and delete the last file.", "Open preview number two and compare it with this one.",
          "Open the mail from Dana and tell me the time.", "Open reminders about the rent and delete them.", "Open calendar week seven and show me Tuesday.", "Open the settings of the page and turn off the sound.", "Open the finder window behind this one and close it.", "Open the calculator page and add the numbers.",
          "Open safari tours in Kenya and sort them by price.", "Open keynote speakers and copy the names."]: add(x, None, True)
# 25: they stop to think, and nothing is taken back.
for i in range(25):
    app, after = APPS[(i * 7) % 20], AFTER[(i * 3 + 4) % 20]
    add([f"Open {app} and [[slnc 900]] {after}.", f"Open {app} [[slnc 700]] and then [[slnc 600]] {after}.", f"Open, um, [[slnc 400]] {app} and {after}.", f"Open {app} and, uh, [[slnc 500]] {after}.", f"Open {app}, [[slnc 1000]] then {after}."][i % 5], app, True)
# 20: the correction comes at the very end, and leaves the app or not.
for i in range(10): add(f"Open {APPS[(i * 3 + 1) % 20]} and {AFTER[(i * 7 + 2) % 20]}. [[slnc 600]] {['No, forget it.', 'Never mind.', 'Wait, cancel that.', 'Actually, do not.', 'Scratch that.'][i % 5]}", None, True)
for x in ["Write to Tom that Tuesday works, [[slnc 300]] no, Wednesday.", "Add two lamps, [[slnc 400]] sorry, three lamps to the basket.", "Delete the second line, [[slnc 300]] I mean the third.", "Book Thursday at eleven, [[slnc 500]] actually at two thirty.", "Move the files to invoices, [[slnc 300]] no, to the archive.",
          "Send it to Dana, [[slnc 400]] wait, not to Dana, to Ines.", "Make it red, [[slnc 300]] no, blue.", "Type hello Mara, [[slnc 400]] sorry, hello Ines.", "Call it budget, [[slnc 300]] or rather, budget twenty twenty seven.", "Scroll up, [[slnc 300]] no, down."]: add(x, None, True)

assert len(out) == 300 and sum(s["hard"] for s in out) == 100, (len(out), sum(s["hard"] for s in out))
print(json.dumps(out, ensure_ascii=False, indent=0))
