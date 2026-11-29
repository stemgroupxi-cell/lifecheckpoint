import '../models/disaster_protocol.dart';

List<DisasterGuide> getDefaultDisasterGuides({bool isFil = false}) {
  if (isFil) return _getFilipinoDisasterGuides();
  return [
    const DisasterGuide(
      type: DisasterType.typhoon,
      overview:
          'The Philippines is struck by an average of 20 tropical cyclones each year. Preparation saves lives before landfall.',
      beforeSteps: [
        'Inspect and reinforce roof, walls, windows, and doors.',
        'Trim tall tree branches near power lines or roof structures.',
        'Charge power banks, mobile phones, flashlights, and emergency radios.',
        'Store at least 1 gallon of drinking water per person per day for 3-5 days.',
        'Review family evacuation routes to designated LGU evacuation centers.',
        'Anchor loose outdoor furniture, signs, and zinc sheets (yero).',
      ],
      duringSteps: [
        'Stay indoors and away from glass windows and sliding doors.',
        'Keep updated via battery-powered radio or offline alerts.',
        'If floodwaters begin to enter, turn off main electricity breakers.',
        'Never wade through floodwaters to avoid leptospirosis and electrocution.',
        'Do not go outside during the "eye" of the typhoon; strong winds will resume suddenly from the opposite direction.',
      ],
      afterSteps: [
        'Wait for official clearance from Manila DRRMO ((02) 8568-6909) or NDRRMC before returning home.',
        'Inspect your house for structural damage, gas leaks, and exposed live wires.',
        'Boil water for drinking or use purification tablets until tested safe.',
        'Clear standing water and debris to prevent dengue mosquito breeding.',
        'Document damage with photos for insurance or LGU relief claims.',
      ],
      essentialSupplies: [
        'Water containers & purification tablets',
        'Canned goods & dry biscuits',
        'Waterproof pouch with valid IDs & cash',
        'LED flashlight & spare batteries',
        'Battery-operated AM/FM radio',
        'First-aid kit & maintenance medications',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.earthquake,
      overview:
          'Earthquakes occur without warning due to active fault systems near the City of Manila (such as the West Valley Fault System).',
      beforeSteps: [
        'Practice "Duck, Cover, and Hold" drills with all household members.',
        'Fasten heavy furniture, cupboards, and appliances securely to walls.',
        'Store breakable items and heavy objects on lower shelves.',
        'Identify safe spots in each room: under sturdy desks or interior door frames.',
        'Keep your Go-Bag placed near the main exit for rapid evacuation.',
      ],
      duringSteps: [
        'DUCK down onto your hands and knees immediately.',
        'COVER your head and neck beneath a sturdy table or desk.',
        'HOLD ON firmly until the shaking completely stops.',
        'If outdoors, move to an open area away from power lines, poles, and glass facades.',
        'If driving, pull over safely away from overpasses and stay inside the vehicle.',
        'Do NOT use elevators under any circumstances.',
      ],
      afterSteps: [
        'Expect aftershocks. Be prepared to Duck, Cover, and Hold again.',
        'Check yourself and family members for injuries and apply first aid.',
        'Check for gas leaks (smell of LPG), fires, and electrical wire damage.',
        'Evacuate the building calmly using stairs. Do not panic or push.',
        'If trapped under debris, use a whistle or tap rhythmically on pipes; avoid shouting to conserve oxygen and reduce dust inhalation.',
      ],
      essentialSupplies: [
        'Emergency whistle (loud signaling)',
        'Heavy-duty work gloves & sturdy shoes',
        'First-aid supplies (gauze, antiseptic, bandages)',
        'Dust masks / N95 masks',
        'Flashlight (do NOT use matches/lighters due to possible gas leaks)',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.flood,
      overview:
          'Monsoon rains (Habagat), tropical cyclones, and Pasig River / estero overflow cause rapid flooding across low-lying City of Manila communities.',
      beforeSteps: [
        'Elevate furniture, appliances, and valuables to upper floors.',
        'Seal important documents in waterproof zip bags.',
        'Clean drainage gutters and community canals to prevent clogging.',
        'Identify local high-ground evacuation shelters in your Manila barangay.',
        'Pre-charge communication devices and power banks.',
      ],
      duringSteps: [
        'Turn off the main electrical switch / breaker before water touches outlets.',
        'Evacuate early if advised by Manila DRRMO ((02) 8568-6909) or barangay officials.',
        'Do NOT walk or drive through moving floodwaters (just 6 inches of rushing water can sweep an adult off their feet).',
        'Wear protective boots if wading is unavoidable to protect against leptospirosis and sharp debris.',
      ],
      afterSteps: [
        'Do not turn electrical appliances back on until thoroughly inspected by an electrician.',
        'Disinfect all items and surfaces that came into contact with floodwaters.',
        'Discard perishable food and medications that touched contaminated water.',
        'Take prophylaxis medication (e.g. Doxycycline) if you had open wounds exposed to floodwater, as directed by health workers.',
      ],
      essentialSupplies: [
        'Emergency raincoats & rubber boots',
        'Waterproof dry bag for survival kit',
        'Drinking water (safe from flood contamination)',
        'Oral rehydration salts & antiseptics',
        'Waterproof LED headlamp or torch',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.fire,
      overview:
          'Structural fires can spread within minutes in dense urban residential zones of Manila. Quick reaction and escape plans are vital.',
      beforeSteps: [
        'Install and test smoke alarms in key living areas.',
        'Keep a working ABC fire extinguisher in the kitchen area.',
        'Map out at least two escape exits for every bedroom and hallway.',
        'Do not octopus-plug appliances or leave phone chargers plugged in unattended.',
        'Keep matches, lighters, and LPG tanks secured and ventilated.',
      ],
      duringSteps: [
        'Crawl low under smoke: clean, breathable air stays within 1 to 2 feet of the floor.',
        'Feel doors with the back of your hand before opening. If hot, use your secondary exit.',
        'GET OUT AND STAY OUT! Never re-enter a burning house for possessions.',
        'If your clothes catch fire: STOP, DROP, AND ROLL immediately.',
        'Call BFP Manila COMMEL ((02) 5336-5138 / 0966-476-9700) or 911 once safely outside.',
      ],
      afterSteps: [
        'Proceed directly to your pre-agreed family assembly point.',
        'Report immediately to firefighters if anyone is missing or unaccounted for.',
        'Seek immediate medical care for burns and smoke inhalation.',
        'Do not re-enter the structure until certified safe by the Fire Marshal.',
      ],
      essentialSupplies: [
        'Smoke & dust filter masks',
        'Small fire blanket / heavy cotton towels',
        'Burn ointment / sterile burn dressings',
        'Pocket flashlight for smoke navigation',
        'Emergency whistle',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.landslide,
      overview:
          'Heavy monsoon rains, typhoons, and earthquakes can trigger sudden landslides and debris flows along steep slopes, riverbanks, and hillside communities.',
      beforeSteps: [
        'Check PHIVOLCS / MGB geohazard maps to see if your barangay is near a landslide-prone slope.',
        'Watch for early warning signs: new cracks in walls or ground, leaning trees/poles, or doors/windows sticking.',
        'Keep drainage channels and gutters clear so rainwater does not saturate slopes behind your home.',
        'Plan at least two evacuation routes moving away from valleys, gullies, and steep embankments.',
      ],
      duringSteps: [
        'Evacuate immediately if you hear rumbling sounds, snapping trees, or see sudden muddy stream surges.',
        'Move quickly to higher, stable ground sideways out of the landslide path — never run straight downhill.',
        'If trapped indoors and unable to escape, curl into a tight ball and shield your head under sturdy furniture.',
        'Stay alert when driving near hillside roads; watch for falling rocks and collapsed pavement.',
      ],
      afterSteps: [
        'Stay away from the slide area — secondary landslides often occur hours after the initial collapse.',
        'Check for injured or trapped neighbors without entering unstable debris; call 911 or Barangay DRRMO.',
        'Watch for flooding caused by landslide debris blocking nearby creeks or drainage canals.',
        'Report broken utility lines, damaged roads, and structural cracks to local authorities before returning.',
      ],
      essentialSupplies: [
        'Emergency whistle (to signal rescuers if trapped)',
        'Sturdy closed-toe shoes & heavy work gloves',
        'High-lumen LED flashlight & spare batteries',
        'Dust / N95 masks & first-aid trauma kit',
        'Waterproof Go-Bag with drinking water & IDs',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.volcanicEruption,
      overview:
          'Nearby volcanic eruptions (such as Taal or Pinatubo) can produce dangerous ashfall and hazardous air quality across the City of Manila.',
      beforeSteps: [
        'Know the danger zones and alert levels set by PHIVOLCS.',
        'Stockpile N95 / KN95 masks for all household members.',
        'Protect water tanks and rainwater harvesting systems from ash contamination.',
        'Ensure livestock and domestic pets have sheltered enclosures.',
      ],
      duringSteps: [
        'Wear N95 masks or damp cloth over nose and mouth when ash is present.',
        'Protect your eyes with goggles; avoid wearing contact lenses.',
        'Close all windows, doors, and fireplace dampers to keep ash out.',
        'Stay indoors unless mandatory evacuation is ordered by authorities.',
        'Turn off air conditioning and ventilation units drawing outside air.',
      ],
      afterSteps: [
        'Carefully sweep ash off roofs to prevent structural collapse (dry ash is heavy; wet ash is twice as heavy).',
        'Do not wash ash down gutters or storm drains as it forms cement-like blockages.',
        'Thoroughly wash vegetables and fruits before eating.',
        'Replace air filters in cars and home ventilation.',
      ],
      essentialSupplies: [
        'N95 particulate respirator masks',
        'Protective eye goggles',
        'Heavy plastic sheeting & duct tape',
        'Bottled drinking water (sealed)',
        'Eye drops / saline solution',
      ],
    ),
  ];
}

List<DisasterGuide> _getFilipinoDisasterGuides() {
  return [
    const DisasterGuide(
      type: DisasterType.typhoon,
      overview:
          'Humigit-kumulang 20 bagyo ang tumatama sa Pilipinas bawat taon. Ang maagang paghahanda ay nakapagliligtas ng buhay bago ang landfall.',
      beforeSteps: [
        'Suriin at patibayin ang bubong, dingding, bintana, at pinto ng bahay.',
        'Putulin ang matataas na sanga ng puno malapit sa linya ng kuryente o bubong.',
        'I-charge nang puno ang mga power bank, cellphone, flashlight, at emergency radio.',
        'Mag-imbak ng kahit 1 galon ng inuming tubig bawat tao kada araw para sa 3–5 araw.',
        'Alamin ang ruta ng paglikas papunta sa opisyal na evacuation center ng Lungsod ng Maynila.',
        'Itali o iligpit ang mga gamit sa labas at maluwag na yero na maaaring liparin ng hangin.',
      ],
      duringSteps: [
        'Manatili sa loob ng bahay at lumayo sa mga salaming bintana at sliding door.',
        'Makinig sa balita gamit ang de-bateryang radyo o offline alert ng app.',
        'Kapag nagsimulang pumasok ang baha, patayin agad ang main electrical breaker.',
        'Huwag lumusong sa baha upang makaiwas sa leptospirosis at pagkakakuryente.',
        'Huwag lumabas kapag tumigil bigla ang hangin ("mata ng bagyo"); muling lalakas ang hangin mula sa kabilang direksyon.',
      ],
      afterSteps: [
        'Maghintay ng opisyal na abiso mula sa Manila DRRMO ((02) 8568-6909) o NDRRMC bago umuwi.',
        'Suriin ang bahay para sa sira sa istruktura, tagas ng LPG, at nakalantad na kawad ng kuryente.',
        'Pakuluan ang inuming tubig o gumamit ng water purification tablets hanggang matiyak na ligtas.',
        'Alisin ang naipong tubig at kalat upang hindi pamahayan ng lamok na may dalang dengue.',
        'Kunan ng larawan ang mga pinsala para sa insurance o tulong mula sa barangay at LGU.',
      ],
      essentialSupplies: [
        'Inuming tubig at water purification tablets',
        'De-latang pagkain at biskwit',
        'Waterproof pouch na may valid ID at cash',
        'LED flashlight at reserbang baterya',
        'De-bateryang AM/FM radio',
        'First-aid kit at mga maintenance na gamot',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.earthquake,
      overview:
          'Ang lindol ay nagaganap nang walang babala dahil sa mga aktibong fault malapit sa Lungsod ng Maynila tulad ng West Valley Fault System.',
      beforeSteps: [
        'Magsanay ng "Duck, Cover, and Hold" drill kasama ang buong pamilya.',
        'I-angkla o itali nang maayos sa dingding ang mabibigat na aparador at appliances.',
        'Ilagay ang mga babasagin at mabibigat na gamit sa mas mababang estante.',
        'Tukuyin ang ligtas na lugar sa bawat silid: sa ilalim ng matibay na mesa o pader na malayo sa salamin.',
        'Ilagay ang Go-Bag malapit sa pangunahing labasan para mabilis madala sa paglikas.',
      ],
      duringSteps: [
        'DUCK — Yumuko at lumuhod agad sa sahig.',
        'COVER — Takpan ang ulo at leeg at sumilong sa ilalim ng matibay na mesa.',
        'HOLD ON — Kumapit nang mahigpit hanggang tumigil nang tuluyan ang pagyanig.',
        'Kung nasa labas, lumipat sa bukas na lugar malayo sa poste ng kuryente, puno, at salamin ng gusali.',
        'Kung nagmamaneho, itabi ang sasakyan malayo sa tulay o overpass at manatili sa loob.',
        'HUWAG gumamit ng elevator kahit kailan habang o pagkatapos ng lindol.',
      ],
      afterSteps: [
        'Maghanda sa mga aftershock; muling gawin ang Duck, Cover, and Hold kung yumanig muli.',
        'Suriin ang sarili at pamilya kung may sugat at magbigay ng paunang lunas.',
        'Suriin kung may amoy ng LPG, sunog, o nasirang kawad ng kuryente.',
        'Lumikas nang mahinahon gamit ang hagdan; huwag magtulakan o mag-panic.',
        'Kung na-trap sa guho, hipan ang pito (whistle) o kumatok sa tubo; iwasang sumigaw upang makatipid ng hangin at hindi makalanghap ng alikabok.',
      ],
      essentialSupplies: [
        'Emergency whistle (malakas na pito)',
        'Makapal na guwantes at matibay na sapatos',
        'First-aid kit (gasa, antiseptic, benda)',
        'Dust mask / N95 mask',
        'Flashlight (HUWAG gumamit ng posporo o lighter dahil sa posibleng tagas ng gas)',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.flood,
      overview:
          'Ang malakas na Habagat, bagyo, at pag-apaw ng Ilog Pasig at mga estero ay mabilis na nagdudulot ng baha sa mabababang lugar ng Maynila.',
      beforeSteps: [
        'Itaas ang mga muwebles, appliances, at mahahalagang gamit sa mataas na palapag.',
        'Isilid ang mahahalagang dokumento sa waterproof na lalagyan o ziploc.',
        'Linisin ang mga alulod at kanal upang hindi mabarahan ang daluyan ng tubig.',
        'Alamin ang pinakamalapit na mataas na evacuation center sa iyong barangay sa Maynila.',
        'I-charge nang buo ang mga cellphone at power bank.',
      ],
      duringSteps: [
        'Patayin ang main electrical switch / breaker bago umabot ang tubig sa mga saksakan.',
        'Lumikas nang maaga kapag nag-abiso ang Manila DRRMO ((02) 8568-6909) o opisyal ng barangay.',
        'HUWAG maglakad o magmaneho sa rumaragasang baha (kahit 6 pulgadang agos ay kayang tumangay ng tao).',
        'Magsuot ng bota kung hindi maiiwasang lumusong upang makaiwas sa leptospirosis at matatalim na bagay.',
      ],
      afterSteps: [
        'Huwag agad buksan ang mga appliances hanggang hindi nasusuri ng electrician.',
        'Linisin at i-disinfect ang lahat ng gamit at sahig na inabot ng baha.',
        'Itapon ang mga pagkain at gamot na nabasa o nadampian ng maruming tubig-baha.',
        'Kumonsulta sa health center para sa prophylaxis (hal. Doxycycline) kung nalusong nang may sugat.',
      ],
      essentialSupplies: [
        'Kapote at bota pang-ulan',
        'Waterproof dry bag para sa Go-Bag',
        'Selyadong inuming tubig',
        'Oral rehydration salts (ORS) at antiseptics',
        'Waterproof na LED flashlight o headlamp',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.fire,
      overview:
          'Mabilis kumalat ang sunog sa siksikang kabahayan sa Maynila. Mahalaga ang mabilis na pagkilos at malinaw na ruta palabas.',
      beforeSteps: [
        'Maglagay at regular na suriin ang smoke alarm sa mahahalagang bahagi ng bahay.',
        'Magkaroon ng gumaganang ABC fire extinguisher sa kusina.',
        'Magplano ng dalawang magkaibang labasan mula sa bawat kwarto at pasilyo.',
        'Iwasan ang octopus wiring at huwag iwang nakasaksak nang walang bantay ang mga charger.',
        'Itago nang ligtas ang posporo, lighter, at tiyaking may bentilasyon ang tangke ng LPG.',
      ],
      duringSteps: [
        'Gumapang nang mababa sa ilalim ng usok: ang malinis na hangin ay nasa 1–2 talampakan mula sa sahig.',
        'Pakiramdaman ang pinto gamit ang likod ng palad bago buksan; kung mainit, gumamit ng ibang labasan.',
        'LUMABAS AGAD AT HUWAG NANG BUMALIK sa nasusunog na bahay para sa gamit.',
        'Kung nasusunog ang damit: HUMINTO, DUMAPA, AT GUMULONG (Stop, Drop, and Roll).',
        'Tawagan ang BFP Manila COMMEL ((02) 5336-5138 / 0966-476-9700) o 911 kapag nasa ligtas na lugar na.',
      ],
      afterSteps: [
        'Magtungo agad sa napagkasunduang family meeting point.',
        'Ipagbigay-alam agad sa mga bumbero kung may nawawalang kasama sa bahay.',
        'Magpatingin agad sa doktor para sa paso o nalanghap na usok.',
        'Huwag muling pumasok sa gusali hanggang hindi idinedeklarang ligtas ng Fire Marshal.',
      ],
      essentialSupplies: [
        'Mask laban sa usok at alikabok',
        'Fire blanket o makapal na tuwalya',
        'Burn ointment at sterile burn dressing',
        'Pocket flashlight para sa makapal na usok',
        'Emergency whistle',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.landslide,
      overview:
          'Ang tuloy-tuloy na ulan, bagyo, at lindol ay maaaring magdulot ng biglaang pagguho ng lupa sa matatarik na dalisdis at pampang ng ilog.',
      beforeSteps: [
        'Suriin ang PHIVOLCS / MGB geohazard map kung malapit sa landslide-prone slope ang iyong lugar.',
        'Magbantay sa mga senyales: bagong bitak sa lupa o pader, nakahilig na puno o poste, o sumisikip na pinto.',
        'Panatilihing malinis ang daluyan ng tubig upang hindi mababad ang lupa sa likod ng bahay.',
        'Magplano ng dalawang ruta ng paglikas palayo sa matatarik na pampang at dalisdis.',
      ],
      duringSteps: [
        'Lumikas agad kung makarinig ng dagundong, nababaling puno, o biglaang maputik na agos.',
        'Lumipat nang pahalang palayo sa direksyon ng pagguho patungo sa mataas at matatag na lupa.',
        'Kung hindi makalabas ng bahay, magbaluktot at protektahan ang ulo sa ilalim ng matibay na muwebles.',
        'Maging alerto habang nagmamaneho malapit sa gilid ng bundok o bitak na kalsada.',
      ],
      afterSteps: [
        'Lumayo sa lugar ng pagguho — maaaring magkaroon pa ng kasunod na landslide makalipas ang ilang oras.',
        'Tumulong mag-ulat ng mga na-trap sa 911 o Barangay DRRMO nang hindi pumapasok sa delikadong guho.',
        'Magbantay sa posibleng baha kung nabarahan ng guho ang kalapit na kanal o sapa.',
        'I-report ang nasirang linya ng kuryente, kalsada, at bitak sa gusali bago bumalik.',
      ],
      essentialSupplies: [
        'Emergency whistle (pang-senyas kung ma-trap)',
        'Matibay na sapatos at makapal na guwantes',
        'Malakas na LED flashlight at reserbang baterya',
        'N95 masks at first-aid trauma kit',
        'Waterproof Go-Bag na may tubig at ID',
      ],
    ),
    const DisasterGuide(
      type: DisasterType.volcanicEruption,
      overview:
          'Ang pagputok ng kalapit na bulkan (tulad ng Taal o Pinatubo) ay maaaring magdala ng mapanganib na ashfall at maruming hangin sa Maynila.',
      beforeSteps: [
        'Alamin ang mga alert level at danger zone na inilalabas ng PHIVOLCS.',
        'Maghanda ng N95 / KN95 mask para sa lahat ng miyembro ng pamilya.',
        'Takpan ang mga tangke ng tubig upang hindi mahulugan ng abo.',
        'Tiyaking may ligtas at saradong masisilungan ang mga alagang hayop.',
      ],
      duringSteps: [
        'Magsuot ng N95 mask o basang tela sa ilong at bibig kapag may ashfall.',
        'Protektahan ang mata gamit ang goggles; iwasang magsuot ng contact lenses.',
        'Isara ang lahat ng bintana, pinto, at lagusan ng hangin upang hindi pumasok ang abo.',
        'Manatili sa loob ng bahay maliban kung may utos ng paglikas mula sa awtoridad.',
        'Patayin ang aircon at bentilador na humihigop ng hangin mula sa labas.',
      ],
      afterSteps: [
        'Maingat na walisin ang naipong abo sa bubong upang hindi bumigay (mas mabigat ang basang abo).',
        'Huwag hugasan ang abo pababa sa kanal o drainage dahil tumitigas ito na parang semento.',
        'Hugasan nang mabuti ang mga gulay at prutas bago kainin.',
        'Palitan o linisin ang air filter ng sasakyan at bentilasyon ng bahay.',
      ],
      essentialSupplies: [
        'N95 particulate respirator masks',
        'Protective eye goggles',
        'Makapal na plastik at duct tape',
        'Selyadong inuming tubig',
        'Eye drops / saline solution',
      ],
    ),
  ];
}
