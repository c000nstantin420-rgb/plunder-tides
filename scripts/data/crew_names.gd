extends RefCounted
## Pirate-era name pools used by CrewGen (scripts/crew/crew_gen.gd).
## English / Dutch / German / Scandinavian flavour. No duplicates inside a list.

func section() -> String:
	return "crew_names"

func get_defs() -> Dictionary:
	return {
		"male": [
			"Jack", "John", "Thomas", "William", "Henry", "Edward",
			"James", "Robert", "Richard", "Samuel", "Joseph", "Benjamin",
			"Daniel", "Matthew", "George", "Charles", "Francis", "Hugh",
			"Roger", "Walter", "Ralph", "Simon", "Stephen", "Nicholas",
			"Tobias", "Ebenezer", "Josiah", "Obadiah", "Bartholomew", "Nathaniel",
			"Timothy", "Zachariah", "Abednego", "Lemuel", "Hiram", "Silas",
			"Reuben", "Gideon", "Caleb", "Isaac", "Willem", "Pieter",
			"Jan", "Dirk", "Hendrik", "Gerrit", "Arend", "Kees",
			"Arie", "Bram", "Casper", "Cornelis", "Frederik", "Jacobus",
			"Lucas", "Maarten", "Michiel", "Nicolaas", "Roelof", "Rutger",
			"Sander", "Teunis", "Wouter", "Adriaan", "Bastiaan", "Diederik",
			"Evert", "Floris", "Gijsbert", "Hessel", "Hans", "Fritz",
			"Karl", "Ludwig", "Otto", "Friedrich", "Heinrich", "Johann",
			"Georg", "Martin", "Nikolaus", "Ulrich", "Werner", "Dieter",
			"Klaus", "Manfred", "Gunther", "Horst", "Jurgen", "Konrad",
			"Lothar", "Matthias", "Moritz", "Ralf", "Siegfried", "Erik",
			"Leif", "Bjorn", "Olaf", "Sven", "Knut", "Nils",
			"Lars", "Magnus", "Ragnar", "Sigurd", "Harald", "Torsten",
			"Ulf", "Vidar", "Axel", "Eskil", "Freyr", "Gunnar",
			"Halvard", "Ivar", "Jarl", "Oskar", "Sten", "Torvald"
		],
		"female": [
			"Anne", "Mary", "Elizabeth", "Jane", "Margaret", "Catherine",
			"Alice", "Agnes", "Barbara", "Beatrice", "Bridget", "Cecily",
			"Clara", "Constance", "Dorothy", "Edith", "Eleanor", "Eliza",
			"Ellen", "Emma", "Esther", "Faith", "Florence", "Grace",
			"Hannah", "Harriet", "Isabella", "Joan", "Julia", "Katherine",
			"Laura", "Lettice", "Lucy", "Lydia", "Martha", "Matilda",
			"Maud", "Miriam", "Molly", "Naomi", "Anna", "Cornelia",
			"Geertruid", "Grietje", "Hendrika", "Johanna", "Jannetje", "Katrien",
			"Lena", "Lysbeth", "Machteld", "Margaretha", "Maria", "Marijke",
			"Neeltje", "Petronella", "Saartje", "Trijntje", "Willemijn", "Annetje",
			"Baukje", "Dina", "Hillegonda", "Joke", "Klaartje", "Maritje",
			"Renske", "Saskia", "Stijntje", "Wilhelmina", "Berta", "Brigitte",
			"Dorothea", "Eva", "Gertrud", "Greta", "Hedwig", "Helga",
			"Hildegard", "Ilse", "Katharina", "Liselotte", "Magdalena", "Margarete",
			"Mathilde", "Ottilie", "Regine", "Rosina", "Sabine", "Sophie",
			"Therese", "Ursula", "Verena", "Walpurga", "Amalia", "Astrid",
			"Birgit", "Brita", "Dagmar", "Elin", "Freya", "Gudrun",
			"Hilda", "Ingrid", "Ingeborg", "Karin", "Kirsten", "Liv",
			"Maja", "Nanna", "Ragnhild", "Runa", "Sigrid", "Signe",
			"Solveig", "Stina", "Thyra", "Ulla", "Vibeke", "Ylva"
		],
		"surname": [
			"Smith", "Jones", "Taylor", "Brown", "Harris", "Thompson",
			"White", "Clarke", "Green", "Baker", "Adams", "Nelson",
			"Carter", "Mitchell", "Roberts", "Turner", "Phillips", "Cooper",
			"Ward", "Morris", "Moore", "Hill", "Young", "King",
			"Wright", "Scott", "Hall", "Allen", "Wood", "Fletcher",
			"Hughes", "Price", "Bell", "Cook", "Gray", "Reeves",
			"Marlowe", "Rackham", "Kidd", "Teach", "Hornigold", "Bonney",
			"Read", "Vane", "Tew", "Van Dijk", "De Vries", "Jansen",
			"Van den Berg", "Bakker", "Visser", "Smit", "Meijer", "De Boer",
			"Mulder", "De Groot", "Bos", "Vos", "Peters", "Hendriks",
			"Van Leeuwen", "Dekker", "Brouwer", "Dijkstra", "Smits", "De Wit",
			"Driessen", "Elzinga", "Engelsman", "Gerritsen", "Hermans", "Hopman",
			"Kuiper", "Kuipers", "Leenders", "Martens", "Mertens", "Nieuwenhuis",
			"Oosterhuis", "Poelman", "Müller", "Schmidt", "Schneider", "Fischer",
			"Weber", "Meyer", "Wagner", "Becker", "Schulz", "Hoffmann",
			"Schäfer", "Koch", "Richter", "Klein", "Wolf", "Schröder",
			"Neumann", "Schwarz", "Zimmermann", "Braun", "Krause", "Hartmann",
			"Lange", "Schmitt", "Werner", "Vogel", "Frank", "Berger",
			"Lehnert", "Brandt", "Andersen", "Johansson", "Nielsen", "Larsen",
			"Hansen", "Pedersen", "Nilsson", "Berg", "Lund", "Dahl",
			"Holm", "Lind", "Ekberg", "Aalto", "Virtanen", "Korhonen",
			"Nieminen", "Mäkinen", "Sorainen", "Lehtonen", "Heikkinen", "Järvi",
			"Salo", "Ranta", "Kettunen", "Laine", "Vuori", "Saari",
			"Hirvonen", "Mäkelä"
		],
		"nickname": [
			"Red", "Black", "Grey", "White", "Salt", "Brine",
			"Tar", "Pitch", "Copper", "Silver", "Golden", "Iron",
			"Steel", "Rust", "Bones", "Crow", "Raven", "Hawk",
			"Wolf", "Fox", "Bull", "Boar", "Bear", "Shark",
			"Eel", "Crab", "Gull", "Rat", "Ghost", "Shadow",
			"Storm", "Thunder", "Lightning", "Flame", "Ash", "Ember",
			"Smoke", "Powder", "Spark", "Sawbones", "Cutlass", "Pistol",
			"Flint", "Anchor", "Compass", "Lantern", "Helm", "Keel",
			"Bowsprit", "Grog", "Rum", "Scurvy", "Pox", "Sly",
			"Lucky", "Mad", "Tiny", "Pegleg", "Hook", "One-Eye"
		]
	}
