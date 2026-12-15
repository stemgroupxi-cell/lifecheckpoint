import '../models/disaster_protocol.dart';

/// City of Manila–focused disaster readiness guides covering the 4 primary urban hazards:
/// 1. General Emergency Readiness (all-hazards & brownout)
/// 2. Flood & Typhoon (Habagat, storms, estero/Pasig River flooding)
/// 3. Structural Fire (dense Manila residential zones)
/// 4. Earthquake (West Valley Fault / urban seismic safety)
List<DisasterGuide> getDefaultDisasterGuides({bool isFil = false}) {
  if (isFil) return _getFilipinoDisasterGuides();
  return [
    const DisasterGuide(
      type: DisasterType.general,
      overview:
          'All-hazards readiness for City of Manila households — covers sudden power outages, early evacuation, family communication, and 72-hour Go-Bag rotation.',
      beforeSteps: [
        'Pack a 72-hour Go-Bag near your main exit with water, easy-open food, medicines, flashlight, whistle, IDs, and small cash.',
        'Agree on two meeting points (outside home + nearest City of Manila evacuation shelter) in your Evacuation Plan.',
        'Save Manila DRRMO ((02) 8568-6909), 911, Red Cross 143, and barangay contacts offline on every family phone.',
        'Know where your main electrical breaker, LPG gas valve, and main water shutoff valve are located.',
        'Download the City of Manila offline map in LifeCheckpoint and keep power banks charged before storm warnings.',
      ],
      duringSteps: [
        'Stay calm, check household members (especially seniors, children, and infants), and grab your Go-Bag.',
        'Listen to official advisories from Manila DRRMO, PAGASA, PHIVOLCS, or your Barangay BDRRMC — avoid unverified rumors.',
        'Turn off main power, gas, and water valves before evacuating if safe to do so.',
        'Use LifeCheckpoint 1-tap Check-In ("I\'m Safe" or "Need Help") so relatives and Manila DRRMO know your status & GPS.',
        'Conserve phone battery (dim screen, disable unused apps) and use the offline Rescue Whistle if stranded.',
      ],
      afterSteps: [
        'Wait for official all-clear from Manila DRRMO or barangay officials before re-entering damaged buildings.',
        'Check for injuries, fallen live wires, gas odors, and contaminated water before using utilities.',
        'Rotate consumed or near-expiry Go-Bag food/water using FIFO ("Eat & Rotate") and log replacement dates in LifeCheckpoint.',
        'Coordinate with your Barangay Hall (BDRRMC) or Manila DRRMO if your household needs relief supplies or medical aid.',
      ],
      essentialSupplies: [
        'Drinking water (3-day supply) & easy-open canned food / crackers',
        'First-aid kit, Paracetamol, ORS & 7-day maintenance meds',
        'Waterproof pouch with valid IDs, medical notes & small bills/coins',
        'LED flashlight, spare batteries, whistle & charged power bank',
        'Battery-operated AM/FM radio & hygiene essentials',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.flood,
      overview:
          'Monsoon rains (Habagat), tropical cyclones, and Pasig River / estero overflow cause rapid street flooding across low-lying City of Manila districts.',
      beforeSteps: [
        'Inspect roofs, windows, and drainage gutters; clear canals near your home to prevent clogging.',
        'Elevate appliances, furniture, and valuables to upper floors and seal IDs in waterproof zip bags.',
        'Store at least 1 gallon of sealed drinking water per person per day for 3 days and charge power banks to 100%.',
        'Check Manila Flood-Watch corridors (España, Taft, Pedro Gil, Rizal Ave., Baseco) and locate your nearest open Manila shelter.',
      ],
      duringSteps: [
        'Turn off the main electrical circuit breaker BEFORE floodwater reaches outlets or appliances.',
        'Evacuate early when advised by Manila DRRMO ((02) 8568-6909) or your Barangay Hall — do not wait for waist-deep water.',
        'NEVER wade or drive through moving floodwater (6 inches of rushing water can knock down an adult; hides open manholes & live wires).',
        'Stay away from glass windows during strong typhoon winds and do not go out during the calm "eye" of the storm.',
      ],
      afterSteps: [
        'Wait for official Manila DRRMO clearance before returning home; never switch wet appliances back on without inspection.',
        'Discard food, water, or medicines that touched floodwater; boil water or use purification tablets until declared safe.',
        'Disinfect flooded floors/surfaces and clear stagnant water to prevent dengue breeding.',
        'Seek Doxycycline prophylaxis at your Manila health center if you waded in floodwater with open wounds.',
      ],
      essentialSupplies: [
        'Sealed drinking water & easy-open canned goods',
        'Waterproof dry bag, raincoats & rubber boots',
        'Oral rehydration salts (ORS), antiseptic & hygiene pack',
        'Waterproof LED flashlight, spare batteries & power bank',
        'Battery-operated AM/FM radio for PAGASA updates',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.fire,
      overview:
          'Structural fires spread rapidly in dense urban neighborhoods across Manila. Early warning, clear exits, and fast escape save lives.',
      beforeSteps: [
        'Do NOT octopus-plug appliances or leave phone chargers and electric fans running unattended.',
        'Keep LPG tanks ventilated, check hoses regularly for leaks, and store matches/lighters away from children.',
        'Keep hallways, stairs, and at least two escape exits per room completely clear of clutter.',
        'Install a smoke alarm if possible and keep a working ABC fire extinguisher or heavy cotton blanket near the kitchen.',
      ],
      duringSteps: [
        'Shout "SUNOG!" to alert household members and neighbors, then evacuate IMMEDIATELY.',
        'Crawl low under smoke — breathable air stays within 1 to 2 feet of the floor; cover nose/mouth with a damp cloth or mask.',
        'Feel closed doors with the back of your hand before opening; if hot, use your alternate exit.',
        'GET OUT AND STAY OUT! Never go back inside a burning house for belongings.',
        'If clothes catch fire: STOP, DROP, AND ROLL. Call BFP Manila COMMEL ((02) 5336-5138 / 0966-476-9700) or 911 once outside.',
      ],
      afterSteps: [
        'Meet at your Evacuation Plan assembly point and do a headcount of all family members.',
        'Immediately inform BFP Manila firefighters if anyone is missing or trapped.',
        'Seek urgent medical care for burns or smoke inhalation (PGH / Ospital ng Maynila / nearest Manila hospital).',
        'Do not re-enter the structure until declared safe by the BFP Fire Marshal.',
      ],
      essentialSupplies: [
        'Dust / smoke filter masks (N95 / KN95)',
        'Burn ointment, sterile gauze & first-aid kit',
        'Pocket LED flashlight & high-decibel whistle',
        'Waterproof pouch with IDs & emergency cash (quick grab)',
        'Heavy cotton towel / fire blanket',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.earthquake,
      overview:
          'Earthquakes strike without warning from active faults near the City of Manila (including the West Valley Fault System). Practice makes reflex survival automatic.',
      beforeSteps: [
        'Practice "Duck, Cover, and Hold" drills with every household member at least twice a year.',
        'Anchor tall cabinets, shelves, and TVs to walls; place heavy and breakable items on lower shelves.',
        'Identify safe cover spots in every room (under sturdy desks/tables, away from glass windows and overhead fixtures).',
        'Keep sturdy closed-toe shoes, a flashlight, and your Go-Bag beside the bed or near the main exit.',
      ],
      duringSteps: [
        'DUCK down onto your hands and knees immediately before shaking knocks you over.',
        'COVER your head and neck beneath a sturdy table/desk, or crouch beside an interior wall away from windows.',
        'HOLD ON firmly until the shaking stops completely.',
        'If outdoors, move into an open space away from buildings, electric poles, billboards, and glass facades.',
        'Do NOT use elevators under any circumstances; if driving, pull over safely away from flyovers and bridges.',
      ],
      afterSteps: [
        'Expect aftershocks — be ready to Duck, Cover, and Hold again at any moment.',
        'Evacuate calmly using stairs; check yourself and relatives for injuries and apply first aid.',
        'Check for LPG gas smells, fires, or cracked walls — do NOT light matches or switches if you smell gas.',
        'If trapped under debris, blow your emergency whistle or tap pipes rhythmically instead of shouting to conserve air.',
      ],
      essentialSupplies: [
        'High-decibel emergency whistle (for trapped signaling)',
        'Sturdy closed-toe shoes & heavy work gloves',
        'First-aid trauma kit (gauze, bandages, antiseptic)',
        'Dust / N95 masks & LED flashlight (never matches/lighters)',
        'Drinking water, biscuits & emergency IDs',
      ],
    ),
  ];
}

List<DisasterGuide> _getFilipinoDisasterGuides() {
  return [
    const DisasterGuide(
      type: DisasterType.general,
      overview:
          'Pangkalahatang gabay sa kahandaan para sa mga pamilya sa Lungsod ng Maynila — saklaw ang biglaang brownout, maagang paglikas, komunikasyon, at 72-oras na Go-Bag.',
      beforeSteps: [
        'Ihanda ang 72-oras na Go-Bag malapit sa pinto: tubig, madaling buksan na pagkain, gamot, flashlight, pito, ID, at barya/cash.',
        'Magkasundo sa dalawang tagpuan (labas ng bahay at pinakamalapit na Manila shelter) sa iyong Plano sa Paglikas.',
        'I-save offline ang Manila DRRMO ((02) 8568-6909), 911, Red Cross 143, at hotline ng barangay sa bawat cellphone.',
        'Alamin kung nasaan ang main electrical breaker, balbula ng LPG, at main water shutoff valve sa bahay.',
        'I-download ang offline na mapa ng Maynila sa LifeCheckpoint at i-charge ang mga power bank bago ang sakuna.',
      ],
      duringSteps: [
        'Manatiling kalmado, tiyaking kumpleto ang pamilya (lalo na senior, bata, at sanggol), at bitbitin ang Go-Bag.',
        'Makinig sa opisyal na abiso ng Manila DRRMO, PAGASA, PHIVOLCS, o BDRRMC — iwasan ang fake news.',
        'Patayin ang kuryente, LPG, at tubig bago lumikas kung ligtas gawin.',
        'Gamitin ang 1-tap Check-In sa LifeCheckpoint ("Ligtas Kami" o "Kailangan ng Tulong") para makita ng pamilya at Manila DRRMO ang GPS mo.',
        'Tipirin ang baterya ng cellphone at gamitin ang offline Rescue Whistle kung ma-trap o kailangan ng tulong.',
      ],
      afterSteps: [
        'Maghintay ng opisyal na abiso mula sa Manila DRRMO o barangay bago bumalik sa napinsalang bahay.',
        'Suriin kung may sugatan, nakalantad na kawad ng kuryente, amoy ng LPG, o maruming tubig bago gumamit ng appliances.',
        'Kainin at palitan (FIFO "Eat & Rotate") ang mga gamit na malapit ma-expire at i-update ang bagong petsa sa LifeCheckpoint.',
        'Makipag-ugnayan sa Barangay Hall (BDRRMC) o Manila DRRMO kung kailangan ng tulong sa pagkain, gamot, o emergency kit.',
      ],
      essentialSupplies: [
        'Inuming tubig (3 araw) at de-latang madaling buksan / biskwit',
        'First-aid kit, Paracetamol, ORS at 7-araw na maintenance na gamot',
        'Waterproof pouch na may valid ID, medical info at maliit na cash',
        'LED flashlight, reserbang baterya, pito at puno na power bank',
        'De-bateryang AM/FM radio at gamit pang-kalinisan',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.flood,
      overview:
          'Ang malakas na Habagat, bagyo, at pag-apaw ng Ilog Pasig at mga estero ay nagdudulot ng mabilis na pagbaha sa mabababang distrito ng Maynila.',
      beforeSteps: [
        'Suriin ang bubong, bintana, at kanal; linisin ang mga baradong alulod bago dumating ang ulan.',
        'Itaas ang mga appliances, muwebles, at mahahalagang gamit; isilid ang ID sa waterproof ziploc.',
        'Mag-imbak ng kahit 1 galon ng inuming tubig kada tao bawat araw sa loob ng 3 araw at i-charge ang power bank.',
        'Suriin ang Manila Flood-Watch (España, Taft, Pedro Gil, Rizal Ave., Baseco) at alamin ang pinakamalapit na bukas na Manila shelter.',
      ],
      duringSteps: [
        'Patayin ang main electrical breaker BAGO umabot ang tubig-baha sa mga saksakan o appliances.',
        'Lumikas nang maaga kapag nag-abiso ang Manila DRRMO ((02) 8568-6909) o Barangay — huwag hintaying umabot sa baywang ang baha.',
        'HUWAG lumusong o magmaneho sa rumaragasang baha (kahit 6 pulgada ay kayang tumangay ng tao at may panganib ng bukas na kanal at kuryente).',
        'Lumayo sa salaming bintana habang malakas ang hangin at huwag lumabas sa "mata ng bagyo".',
      ],
      afterSteps: [
        'Hintayin ang opisyal na clearance mula sa Manila DRRMO bago umuwi; huwag buksan ang nabasang appliances nang hindi nasusuri.',
        'Itapon ang pagkain o gamot na nabasa ng baha; pakuluan ang inuming tubig hanggang matiyak na malinis.',
        'I-disinfect ang sahig at alisin ang naipong tubig upang maiwasan ang lamok na may dengue.',
        'Kumonsulta sa health center para sa Doxycycline prophylaxis kung nalusong sa baha nang may sugat.',
      ],
      essentialSupplies: [
        'Selyadong inuming tubig at de-latang madaling buksan',
        'Waterproof dry bag, kapote at bota pang-baha',
        'Oral rehydration salts (ORS), antiseptic at hygiene pack',
        'Waterproof na LED flashlight, baterya at power bank',
        'De-bateryang AM/FM radio para sa balita ng PAGASA',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.fire,
      overview:
          'Mabilis kumalat ang sunog sa siksikang kabahayan sa Lungsod ng Maynila. Ang maagang babala at mabilis na paglabas ay nakapagliligtas ng buhay.',
      beforeSteps: [
        'Iwasan ang octopus wiring at huwag iwang nakasaksak nang walang bantay ang mga charger at electric fan.',
        'Tiyaking may bentilasyon ang tangke ng LPG, suriin ang hose kung may tagas, at ilayo sa bata ang posporo at lighter.',
        'Panatilihing malinis at walang harang ang pasilyo, hagdan, at dalawang labasan ng bawat silid.',
        'Maglagay ng smoke alarm kung kaya at maghanda ng gumaganang fire extinguisher o makapal na tuwalya sa kusina.',
      ],
      duringSteps: [
        'Sumigaw ng "SUNOG!" upang gisingin ang pamilya at kapitbahay, at lumabas AGAD.',
        'Gumapang nang mababa sa ilalim ng usok (ang malinis na hangin ay nasa 1–2 talampakan mula sahig); takpan ang ilong ng basang tela o mask.',
        'Pakiramdaman ang pinto gamit ang likod ng palad bago buksan; kung mainit, gumamit ng ibang labasan.',
        'LUMABAS AT HUWAG NANG BUMALIK sa nasusunog na bahay para kunin ang mga gamit.',
        'Kung nasusunog ang damit: HUMINTO, DUMAPA, AT GUMULONG. Tawagan ang BFP Manila COMMEL ((02) 5336-5138 / 0966-476-9700) o 911 sa labas.',
      ],
      afterSteps: [
        'Magtipon sa napagkasunduang tagpuan sa iyong Plano sa Paglikas at bilangin ang lahat ng kasama.',
        'Ipagbigay-alam agad sa mga bumbero ng BFP Manila kung may nawawala o na-trap.',
        'Magpatingin agad sa ospital (PGH / Ospital ng Maynila) para sa paso o nalanghap na usok.',
        'Huwag muling pumasok sa gusali hanggang hindi idinedeklarang ligtas ng Fire Marshal.',
      ],
      essentialSupplies: [
        'Mask laban sa usok at alikabok (N95 / KN95)',
        'Burn ointment, sterile gauze at first-aid kit',
        'Pocket LED flashlight at malakas na pito (whistle)',
        'Waterproof pouch na may ID at cash (madaling bitbitin)',
        'Makapal na tuwalya o fire blanket',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.earthquake,
      overview:
          'Nagaganap ang lindol nang walang babala mula sa mga aktibong fault malapit sa Maynila tulad ng West Valley Fault System.',
      beforeSteps: [
        'Magsanay ng "Duck, Cover, and Hold" kasama ang buong pamilya kahit dalawang beses sa isang taon.',
        'Itali o i-angkla sa dingding ang matataas na aparador at TV; ilagay ang mabibigat na gamit sa mababang estante.',
        'Tukuyin ang ligtas na masisilungan sa bawat silid (ilalim ng matibay na mesa, malayo sa salamin at nakabiting gamit).',
        'Magtabi ng matibay na sapatos, flashlight, at Go-Bag malapit sa kama o pangunahing pinto.',
      ],
      duringSteps: [
        'DUCK — Yumuko at lumuhod agad sa sahig bago ka matumba ng pagyanig.',
        'COVER — Takpan ang ulo at leeg sa ilalim ng matibay na mesa o sumiksik sa panloob na pader malayo sa salamin.',
        'HOLD ON — Kumapit nang mahigpit hanggang tumigil nang tuluyan ang pagyanig.',
        'Kung nasa labas, lumipat sa bukas na lugar malayo sa gusali, poste ng kuryente, billboard, at salamin.',
        'HUWAG gumamit ng elevator; kung nagmamaneho, itabi ang sasakyan malayo sa tulay at flyover.',
      ],
      afterSteps: [
        'Maghanda sa mga aftershock at muling gawin ang Duck, Cover, and Hold kung yumanig muli.',
        'Lumikas nang mahinahon gamit ang hagdan; suriin ang sarili at pamilya kung may sugat at lapatan ng paunang lunas.',
        'Suriin kung may amoy ng LPG, sunog, o bitak sa pader — HUWAG magsindi ng posporo o switch kung may amoy ng gas.',
        'Kung na-trap sa guho, hipan ang pito (whistle) o kumatok sa tubo sa halip na sumigaw upang makatipid ng hangin.',
      ],
      essentialSupplies: [
        'Malakas na emergency whistle (pang-senyas kung ma-trap)',
        'Matibay na saradong sapatos at makapal na guwantes',
        'First-aid trauma kit (gasa, benda, antiseptic)',
        'Dust / N95 mask at LED flashlight (huwag posporo/lighter)',
        'Inuming tubig, biskwit at mahahalagang ID',
      ],
    ),
  ];
}
