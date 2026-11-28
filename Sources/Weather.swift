// Погода: идёт ли сейчас снег на улице.
// Приложение «Погода» не отдаёт данные другим программам, поэтому берём те же данные
// из бесплатного Open-Meteo (без ключа). Запрос раз в 15 минут, ответ — пара сотен байт.

import Cocoa
import CoreLocation

struct WeatherNow {
    let code: Int
    let temp: Double
    let windKmh: Double
    let place: String

    // коды WMO: 71/73/75 — снег, 77 — снежные зёрна, 85/86 — снегопад-ливень
    var snowing: Bool { [71, 73, 75, 77, 85, 86].contains(code) }
    var intensity: Int { [75, 86].contains(code) ? 2 : (code == 73 ? 1 : 0) }
    var wind: Int { windKmh < 8 ? 0 : (windKmh < 25 ? 1 : 2) }

    var text: String {
        switch code {
        case 0: return L("ясно", "clear")
        case 1, 2: return L("переменная облачность", "partly cloudy")
        case 3: return L("пасмурно", "overcast")
        case 45, 48: return L("туман", "fog")
        case 51...57: return L("морось", "drizzle")
        case 61...67: return L("дождь", "rain")
        case 71, 73, 75, 77: return L("снег", "snow")
        case 80...82: return L("ливень", "showers")
        case 85, 86: return L("снегопад", "snow showers")
        case 95...99: return L("гроза", "thunderstorm")
        default: return "—"
        }
    }
}

final class WeatherSync: NSObject, CLLocationManagerDelegate {
    var now: WeatherNow?
    var onUpdate: (() -> Void)?
    private var problem: String?
    private var timer: Timer?
    private var loc: CLLocationManager?
    private var coord: (lat: Double, lon: Double, name: String)?
    private let session = URLSession(configuration: .ephemeral)

    var statusText: String {
        if let p = problem { return p }
        guard let w = now else { return L("Узнаю погоду…", "Checking the weather…") }
        let t = String(format: "%+.0f°", w.temp).replacingOccurrences(of: "-", with: "−")
        let tail = w.snowing ? L("идёт снег ❄", "snowing ❄") : L("\(w.text) — ждём снега", "\(w.text) — waiting for snow")
        return "\(w.place), \(t), \(tail)"
    }

    func start() {
        stop()
        let tm = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(tm, forMode: .common)
        timer = tm
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshObjc),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        refresh()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        loc?.delegate = nil; loc = nil
        now = nil; problem = nil
    }

    @objc private func refreshObjc() { refresh() }

    func refresh() {
        let d = UserDefaults.standard
        if let name = d.string(forKey: "cityName") {
            coord = (d.double(forKey: "cityLat"), d.double(forKey: "cityLon"), name)
            fetch()
        } else if let c = coord {
            coord = c; fetch()
        } else {
            requestLocation()
        }
    }

    // MARK: город вручную

    func setCity(_ name: String, done: @escaping (Bool) -> Void) {
        var comp = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comp.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1"), .init(name: "language", value: "ru")]
        session.dataTask(with: comp.url!) { [weak self] data, _, _ in
            var ok = false
            if let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let r = (j["results"] as? [[String: Any]])?.first,
               let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double {
                let n = r["name"] as? String ?? name
                let d = UserDefaults.standard
                d.set(n, forKey: "cityName"); d.set(lat, forKey: "cityLat"); d.set(lon, forKey: "cityLon")
                ok = true
            }
            DispatchQueue.main.async {
                if ok { self?.problem = nil; self?.refresh() }
                done(ok)
            }
        }.resume()
    }

    func clearCity() {
        let d = UserDefaults.standard
        for k in ["cityName", "cityLat", "cityLon"] { d.removeObject(forKey: k) }
        coord = nil; now = nil
        refresh()
    }

    // MARK: геопозиция (точность ~3 км, только для погоды)

    private func requestLocation() {
        if loc == nil {
            let m = CLLocationManager()
            m.delegate = self
            m.desiredAccuracy = kCLLocationAccuracyThreeKilometers
            loc = m
        }
        guard let m = loc else { return }
        switch m.authorizationStatus {
        case .notDetermined: m.requestWhenInUseAuthorization()
        case .denied, .restricted: setProblem(L("Нет доступа к геопозиции — укажите город", "No location access — set a city"))
        default: m.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .authorized, .authorizedAlways: m.requestLocation()
        case .denied, .restricted: setProblem(L("Нет доступа к геопозиции — укажите город", "No location access — set a city"))
        default: break
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        // округляем до ~1 км — точнее для погоды не нужно
        let lat = (l.coordinate.latitude * 100).rounded() / 100
        let lon = (l.coordinate.longitude * 100).rounded() / 100
        coord = (lat, lon, L("Здесь", "Here"))
        CLGeocoder().reverseGeocodeLocation(l) { [weak self] pm, _ in
            if let city = pm?.first?.locality, let c = self?.coord { self?.coord = (c.lat, c.lon, city) }
            self?.fetch()
        }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        setProblem(L("Не удалось определить место — укажите город", "Couldn't get location — set a city"))
    }

    // MARK: запрос погоды

    private func fetch() {
        guard let c = coord else { return }
        var comp = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comp.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", c.lat)),
            .init(name: "longitude", value: String(format: "%.2f", c.lon)),
            .init(name: "current", value: "weather_code,temperature_2m,wind_speed_10m"),
        ]
        session.dataTask(with: comp.url!) { [weak self] data, _, _ in
            guard let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cur = j["current"] as? [String: Any],
                  let code = (cur["weather_code"] as? NSNumber)?.intValue else {
                DispatchQueue.main.async { self?.setProblem(L("Нет связи с сервером погоды", "Weather service unreachable")) }
                return
            }
            let w = WeatherNow(code: code,
                               temp: (cur["temperature_2m"] as? NSNumber)?.doubleValue ?? 0,
                               windKmh: (cur["wind_speed_10m"] as? NSNumber)?.doubleValue ?? 0,
                               place: c.name)
            DispatchQueue.main.async {
                self?.problem = nil
                self?.now = w
                self?.onUpdate?()
            }
        }.resume()
    }

    private func setProblem(_ s: String) {
        problem = s
        onUpdate?()
    }
}
