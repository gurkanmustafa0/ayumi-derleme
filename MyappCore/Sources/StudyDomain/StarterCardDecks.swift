import Foundation






public enum StarterCardDecks {
    public struct Deck: Sendable {
        public let fileName: String
        public let title: String
        public let cardCount: Int
        public let json: String
        public var data: Data { Data(json.utf8) }
    }

    public static let all: [Deck] = [neurophysiology]

    public static let neurophysiology = Deck(fileName: "neurophysiology.tr.json", title: "Sinir fizyolojisi", cardCount: 50, json: #"""
{
  "contentVersion": 1,
  "deckId": "tus-physiology-neurophysiology",
  "language": "tr",
  "course": "Fizyoloji",
  "topic": "Sinir Fizyolojisi",
  "scope": "Membran potansiyeli, aksiyon potansiyeli, akson iletimi ve miyelin, sinaptik iletim ve temel reseptörler. Kitap baskısı veya sayfa eşlemesi içermez.",
  "sources": {
    "openstax-ap": "https://openstax.org/books/anatomy-and-physiology-2e/pages/12-4-the-action-potential",
    "openstax-syn": "https://openstax.org/books/anatomy-and-physiology-2e/pages/12-5-communication-between-neurons",
    "openstax-tissue": "https://openstax.org/books/anatomy-and-physiology-2e/pages/12-2-nervous-tissue",
    "purves-ions": "https://www.ncbi.nlm.nih.gov/books/NBK11054/",
    "purves-ap": "https://www.ncbi.nlm.nih.gov/books/NBK10844/",
    "purves-myelin": "https://www.ncbi.nlm.nih.gov/books/NBK10921/",
    "purves-syn": "https://www.ncbi.nlm.nih.gov/books/NBK11001/",
    "purves-glu": "https://www.ncbi.nlm.nih.gov/books/NBK10802/",
    "purves-gaba": "https://www.ncbi.nlm.nih.gov/books/NBK10977/"
  },
  "cards": [
    {
      "id": "tus-phys-neuro-001",
      "subtopic": "Membran potansiyeli",
      "front": "Membran potansiyelinde −70 mV ifadesi neyi anlatır?",
      "back": "Hücre içi, hücre dışı referansa göre 70 mV daha negatiftir.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-002",
      "subtopic": "Membran potansiyeli",
      "front": "İyonlar için elektrokimyasal gradyanın iki bileşeni nedir?",
      "back": "Konsantrasyon farkı ve elektriksel potansiyel farkı. İyonun net akışı ikisinin bileşkesine bağlıdır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-003",
      "subtopic": "Membran potansiyeli",
      "front": "İstirahatte nöronun potansiyeli neden Eₖ’ye Eₙₐ’dan daha yakındır?",
      "back": "İstirahat membranı K⁺’a Na⁺’dan daha geçirgendir; K⁺ sızıntısı daha baskındır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-004",
      "subtopic": "Membran potansiyeli",
      "front": "İstirahatte K⁺ kanalı açıldığında K⁺ hangi yönde akar ve Vm neye yaklaşır?",
      "back": "Tipik nöronda Vm, Eₖ’den daha pozitiftir; K⁺ dışarı çıkar ve Vm, Eₖ’ye yaklaşır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-005",
      "subtopic": "Membran potansiyeli",
      "front": "Nernst potansiyelinde bir iyonun net akımı nasıldır?",
      "back": "O iyonun elektriksel ve kimyasal itici güçleri dengededir; kanal açık olsa da net akım sıfırdır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-006",
      "subtopic": "Membran potansiyeli",
      "front": "Nernst ve Goldman denklemlerinin temel farkı nedir?",
      "back": "Nernst tek bir iyonun denge potansiyelini, Goldman birden çok iyonun gradyanı ve göreli geçirgenliğine göre membran potansiyelini tahmin eder.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-007",
      "subtopic": "Membran potansiyeli",
      "front": "Tipik istirahat Vm’sinde sızıntı Na⁺ kanallarının açılması Vm’yi nasıl değiştirir?",
      "back": "Na⁺ içeri akar; Vm daha pozitif olan Eₙₐ’ya yaklaşır ve membran depolarize olur.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-008",
      "subtopic": "Membran potansiyeli",
      "front": "Na⁺/K⁺-ATPaz bir ATP başına hangi yönde kaç iyon taşır?",
      "back": "3 Na⁺ dışarı, 2 K⁺ içeri. Böylece hücre dışına net bir pozitif yük taşınır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-009",
      "subtopic": "Membran potansiyeli",
      "front": "Na⁺/K⁺-ATPazın aksiyon potansiyelindeki temel rolü nedir?",
      "back": "Na⁺ ve K⁺ gradyanlarını uzun vadede korur; tek bir aksiyon potansiyelinin hızlı repolarizasyonunu pompa yapmaz.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-010",
      "subtopic": "Membran potansiyeli",
      "front": "Dış K⁺ düzeyi arttığında, diğer etkenler sabitse nöronun istirahat Vm’si nasıl değişir?",
      "back": "K⁺ gradyanı küçülür, Eₖ daha az negatif olur; istirahat Vm’si genellikle depolarize olur.",
      "sourceIds": [
        "openstax-ap",
        "purves-ions"
      ]
    },
    {
      "id": "tus-phys-neuro-011",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Aksiyon potansiyeli çoğu nöronda neden aksonun başlangıç segmentinde tetiklenir?",
      "back": "Bu bölgede voltaj kapılı Na⁺ kanalları yoğundur; eşik daha kolay aşılır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-012",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Eşikten sonra yükselen fazı oluşturan pozitif geri besleme nedir?",
      "back": "Depolarizasyon Na⁺ kanallarını açar; içeri giren Na⁺ membranı daha da depolarize ederek daha çok kanal açar.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-013",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Aksiyon potansiyelinin tepe noktasından sonra Na⁺ akımı neden azalır?",
      "back": "Voltaj kapılı Na⁺ kanalları inaktive olur. Depolarizasyon sürse de bu kanallar geçici olarak iletmez.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-014",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Aksiyon potansiyelinin repolarizasyonunda hangi iyon akımı baskındır?",
      "back": "Gecikmeli açılan voltaj kapılı K⁺ kanallarından K⁺ çıkışı; Na⁺ kanallarının inaktivasyonu da depolarizan akımı azaltır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-015",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Aksiyon potansiyeli sonunda görülen kısa hiperpolarizasyonun nedeni nedir?",
      "back": "K⁺ iletkenliği bir süre yüksek kalır; Vm, istirahat değerinden daha negatif olan Eₖ’ye yaklaşır.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-016",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Mutlak refrakter dönemde neden ikinci aksiyon potansiyeli başlatılamaz?",
      "back": "Yeterli sayıda voltaj kapılı Na⁺ kanalı henüz inaktivasyondan çıkmamıştır; daha güçlü uyarı bunu aşamaz.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-017",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Göreceli refrakter dönemde ikinci aksiyon potansiyeli için neden daha güçlü uyarı gerekir?",
      "back": "Bazı Na⁺ kanalları toparlanmıştır ama K⁺ iletkenliği hâlâ yüksek ve/veya Na⁺ kanalı erişilebilirliği normalden düşüktür.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-018",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Aynı aksonda eşik üstü uyaranın şiddeti artınca tek bir impulsun genliği ne olur?",
      "back": "Belirgin artmaz; aksiyon potansiyeli ya hep ya hiçtir. Daha güçlü sürekli uyarı genellikle impuls sıklığını artırabilir.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-019",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Yerel dereceli potansiyelin genliği mesafeyle nasıl değişir?",
      "back": "Pasif yayılırken azalır; aksiyon potansiyeli ise akson boyunca yeniden üretildiği için aynı şekilde sönmez.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-020",
      "subtopic": "Aksiyon potansiyeli",
      "front": "Na⁺ kanalı inaktivasyondan çıkmak için hangi Vm değişikliğine ihtiyaç duyar?",
      "back": "Membran yeniden daha negatif değerlere dönmelidir; repolarizasyon kanalların tekrar açılabilir duruma gelmesini sağlar.",
      "sourceIds": [
        "openstax-ap",
        "purves-ap"
      ]
    },
    {
      "id": "tus-phys-neuro-021",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Aktif bir akson bölgesi, bir sonraki bölgeyi nasıl eşiğe getirir?",
      "back": "Yerel akım komşu membranı depolarize eder. Eşik aşılırsa o bölgede voltaj kapılı Na⁺ kanalları yeni impuls üretir.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-022",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Akson çapı büyüyünce iletim neden hızlanır?",
      "back": "Akson içi boyuna direnç düşer; yerel akım akson boyunca daha uzağa ve etkili yayılır.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-023",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Miyelin akson membranının direncini nasıl değiştirir?",
      "back": "Membran direncini artırır; internoddan dışarı daha az akım sızar.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-024",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Miyelin akson membranının kapasitansını nasıl değiştirir?",
      "back": "Kapasitansı azaltır; internod membranının voltajını değiştirmek için daha az yük gerekir.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-025",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Miyelinli aksonda aksiyon potansiyeli hangi bölgede yeniden üretilir?",
      "back": "Voltaj kapılı Na⁺ kanallarının yoğun olduğu Ranvier düğümlerinde.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-026",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Ranvier düğümleri arasındaki miyelinli segmentte sinyal nasıl ilerler?",
      "back": "Akım çoğunlukla pasif yayılır. Sonraki düğümde eşik aşılırsa aksiyon potansiyeli yeniden oluşur.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-027",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Bir oligodendrosit ile bir miyelin yapan Schwann hücresi kaç akson segmentini sarabilir?",
      "back": "Bir oligodendrosit birden çok segmenti, çoğu zaman farklı aksonlarda miyelinleyebilir. Bir Schwann hücresi tek aksonda tek internodu miyelinler.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-028",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Demiyelinizasyon neden yalnız yavaşlamaya değil, bazen tam iletim bloğuna da yol açar?",
      "back": "Akım sızıntısı artar; sonraki düğüme ulaşan depolarizasyon eşik altı kalabilir.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-029",
      "subtopic": "Akson iletimi ve miyelin",
      "front": "Aksonun ortasına dışarıdan uyarı verilirse impuls iki yöne gidebilir mi?",
      "back": "Evet. Başlangıçta her iki komşu bölge de uyarılabilir durumdaysa impuls iki yöne yayılabilir.",
      "sourceIds": [
        "openstax-ap",
        "openstax-tissue",
        "purves-myelin"
      ]
    },
    {
      "id": "tus-phys-neuro-030",
      "subtopic": "Sinaptik iletim",
      "front": "Kimyasal sinapsta presinaptik impuls, nörotransmitter salınımını nasıl tetikler?",
      "back": "Terminal depolarizasyonu voltaj kapılı Ca²⁺ kanallarını açar. Ca²⁺ girişi vezikül füzyonunu ve salınımı tetikler.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-031",
      "subtopic": "Sinaptik iletim",
      "front": "Presinaptik Ca²⁺ girişi azalırsa vezikül salınım olasılığı ne olur?",
      "back": "Genellikle düşer; terminaldeki Ca²⁺ artışı vezikül füzyonunun temel tetikleyicisidir.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-032",
      "subtopic": "Sinaptik iletim",
      "front": "Kimyasal sinapsta iletim neden genellikle tek yönlüdür?",
      "back": "Salınım düzeneği presinaptik uçta, ilgili yanıtı oluşturan reseptörler karşı hücrenin postsinaptik zarındadır.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-033",
      "subtopic": "Sinaptik iletim",
      "front": "Elektriksel sinapsta akım hücreler arasında nasıl geçer?",
      "back": "Gap junction (oluklu bağlantı) kanalları iki hücrenin sitoplazmasını bağlar; iyonik akım doğrudan geçer.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-034",
      "subtopic": "Sinaptik iletim",
      "front": "Kimyasal sinaps neden elektriksel sinapstan daha gecikmelidir?",
      "back": "Ca²⁺ girişi, vezikül salınımı, aralıkta difüzyon ve reseptör aktivasyonu gibi ara basamaklar vardır.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-035",
      "subtopic": "Sinaptik iletim",
      "front": "Eksitatör postsinaptik potansiyelin (EPSP) nöronun ateşleme olasılığına etkisi nedir?",
      "back": "Artırır; tipik hızlı EPSP membranı aksiyon potansiyeli eşiğine yaklaştırır.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-036",
      "subtopic": "Sinaptik iletim",
      "front": "İnhibitör postsinaptik potansiyelin (IPSP) ölçütü mutlaka hiperpolarizasyon mudur?",
      "back": "Hayır. Bir sinyal, membranı daha negatif yapmadan da sonraki uyarıcı girdinin etkisini azaltıp ateşlemeyi baskılayabilir.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-037",
      "subtopic": "Sinaptik iletim",
      "front": "Uzaysal toplamaya örnek nedir?",
      "back": "Farklı sinapslardan yakın zamanda gelen postsinaptik potansiyellerin birlikte etkili olması.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-038",
      "subtopic": "Sinaptik iletim",
      "front": "Zamansal toplamaya örnek nedir?",
      "back": "Aynı sinapsta bir sonraki postsinaptik potansiyelin, bir önceki sönmeden gelmesi.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-039",
      "subtopic": "Sinaptik iletim",
      "front": "Presinaptik inhibisyon ile postsinaptik inhibisyonun temel farkı nedir?",
      "back": "İlki belirli bir terminalden transmitter salınımını azaltır. İkincisi hedef hücrenin gelen girdilere yanıtını değiştirip ateşleme olasılığını düşürür.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-040",
      "subtopic": "Sinaptik iletim",
      "front": "Bir transmitterin sinaptik etkisi hangi yollarla sonlanabilir?",
      "back": "Geri alım, enzimatik yıkım veya sinaptik aralıktan difüzyon; baskın yol transmittere göre değişir.",
      "sourceIds": [
        "openstax-syn",
        "purves-syn"
      ]
    },
    {
      "id": "tus-phys-neuro-041",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "İyonotropik ve metabotropik reseptör arasındaki işlevsel fark nedir?",
      "back": "İyonotropik reseptörün kendisi iyon kanalıdır ve yanıtı genellikle hızlıdır. Metabotropik reseptör G proteini üzerinden dolaylı etki eder; yanıt çoğu kez daha yavaş ve uzundur.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-042",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "Beyindeki başlıca eksitatör nörotransmitter hangisidir?",
      "back": "Glutamat.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-043",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "Erişkin beyinde başlıca inhibitör nörotransmitter hangisidir?",
      "back": "GABA (gamma-aminobutyric acid; gama-aminobütirik asit).",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-044",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "Omurilikte hızlı inhibitör iletimin önemli nörotransmitterlerinden biri hangisidir?",
      "back": "Glisin; omurilik ve beyin sapında önemlidir.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-045",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "GABA-A reseptörü iyonotropik mi, metabotropik mi ve başlıca hangi iyona geçirgendir?",
      "back": "İyonotropiktir; başlıca Cl⁻ geçirir. Etkinin yönü Cl⁻ gradyanına, ateşleme üzerindeki etkisi de iletkenlik artışına bağlıdır.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-046",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "GABA-B reseptörü postsinaptik membranı hangi mekanizmayla baskılayabilir?",
      "back": "Gi/o ile eşleşen metabotropik reseptördür. K⁺ kanallarını dolaylı açarak membranı Eₖ’ye yaklaştırabilir.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-047",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "GABA-B aktivasyonu presinaptik uçta salınımı nasıl azaltabilir?",
      "back": "Voltaj kapılı Ca²⁺ kanallarını baskılayabilir; daha az Ca²⁺ girişi daha az vezikül salınımı demektir.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-048",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "Glutamaterjik sinapsta hızlı uyarıcı yanıtın büyük kısmını hangi reseptör taşır?",
      "back": "AMPA reseptörü. İyonotropik katyon kanalıdır; tipik istirahatte net içeri akım membranı depolarize eder.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-049",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "NMDA reseptöründen belirgin iyon akımı oluşması için hangi koşullar gerekir?",
      "back": "Glutamat ve bir eş agonist (glisin veya D-serin) bağlanmalı; depolarizasyon voltaja bağlı Mg²⁺ blokunu azaltmalıdır.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    },
    {
      "id": "tus-phys-neuro-050",
      "subtopic": "Nörotransmitterler ve reseptörler",
      "front": "NMDA reseptörü açıldığında sinaptik plastisite açısından önemli iyon hangisidir?",
      "back": "Ca²⁺. Hücre içine girişi, sinaptik gücü değiştirebilen hücre içi sinyal yollarını başlatır.",
      "sourceIds": [
        "openstax-syn",
        "purves-glu",
        "purves-gaba"
      ]
    }
  ]
}
"""#)
}
