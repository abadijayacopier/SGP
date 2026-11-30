import { NextResponse } from 'next/server';
import { LEMBEYAN_POI_LIST } from '@/lib/erdkk-format';

export interface GeocodeItem {
  id: string;
  name: string;
  address: string;
  lat: number;
  lng: number;
  source: string;
  category?: string;
  distanceKm?: number;
}

// Koordinat pusat Kecamatan Lembeyan, Kabupaten Magetan
const LEMBEYAN_LAT = -7.7475;
const LEMBEYAN_LNG = 111.3822;

function haversineKm(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const toRad = (v: number) => (v * Math.PI) / 180;
  const R = 6371;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) * Math.sin(dLon / 2);
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// Deteksi langsung input koordinat GPS (misal "-7.7484, 111.3822" atau link Google Maps)
function parseCoordinateInput(raw: string): { lat: number; lng: number } | null {
  const match = raw.match(/(-?\d{1,2}\.\d{3,})\s*[, ]\s*(-?\d{1,3}\.\d{3,})/);
  if (!match) return null;
  const lat = parseFloat(match[1]);
  const lng = parseFloat(match[2]);
  if (isNaN(lat) || isNaN(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
    return null;
  }
  return { lat, lng };
}

// Engine 1: Google Maps Live (untuk landmark, pasar, kantor, toko tunggal di Lembeyan/Magetan)
async function fetchGoogleMapsLive(
  q: string
): Promise<Array<{ name: string; address: string; lat: number; lng: number }>> {
  try {
    const res = await fetch(
      'https://www.google.com/search?tbm=map&hl=id&gl=id&q=' + encodeURIComponent(q),
      {
        headers: {
          'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
          'Accept-Language': 'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
        },
        signal: AbortSignal.timeout(4000),
      }
    );
    const text = await res.text();
    const clean = text.replace(/^[\)\}\]\'\s]+/, '');
    const data = JSON.parse(clean);
    const results: Array<{ name: string; address: string; lat: number; lng: number }> = [];
    const seen = new Set<string>();

    function findPlaces(obj: any) {
      if (!obj || typeof obj !== 'object') return;
      if (Array.isArray(obj)) {
        if (
          obj.length >= 19 &&
          Array.isArray(obj[9]) &&
          typeof obj[9][2] === 'number' &&
          typeof obj[9][3] === 'number' &&
          typeof obj[11] === 'string'
        ) {
          const lat = obj[9][2];
          const lng = obj[9][3];
          const name = obj[11];
          const address =
            (typeof obj[18] === 'string' ? obj[18] : '') ||
            (Array.isArray(obj[2]) ? obj[2].filter((x: any) => typeof x === 'string').join(', ') : '');
          const key = `${lat.toFixed(5)},${lng.toFixed(5)}`;
          if (name && lat && lng && !seen.has(key)) {
            seen.add(key);
            results.push({ name, address, lat, lng });
          }
        }
        for (const item of obj) findPlaces(item);
      }
    }
    findPlaces(data);
    return results;
  } catch {
    return [];
  }
}

// Engine 2: Photon Komoot (OpenStreetMap Fast POI Autocomplete — sangat baik untuk Indomaret, Masjid, Sekolah, Toko, Jalan sekitar Magetan)
async function fetchPhotonPois(
  q: string,
  useLocalBbox: boolean
): Promise<Array<{ name: string; address: string; lat: number; lng: number; category?: string }>> {
  try {
    const bboxParam = useLocalBbox ? '&bbox=111.15,-7.95,111.65,-7.50' : '';
    const url = `https://photon.komoot.io/api/?q=${encodeURIComponent(q)}&lat=${LEMBEYAN_LAT}&lon=${LEMBEYAN_LNG}${bboxParam}&limit=8`;
    const res = await fetch(url, {
      headers: { Accept: 'application/json' },
      signal: AbortSignal.timeout(3500),
    });
    const data = await res.json();
    const features = Array.isArray(data?.features) ? data.features : [];
    const out: Array<{ name: string; address: string; lat: number; lng: number; category?: string }> = [];

    for (const f of features) {
      const coords = f?.geometry?.coordinates;
      const props = f?.properties || {};
      if (!Array.isArray(coords) || coords.length < 2) continue;
      const lng = Number(coords[0]);
      const lat = Number(coords[1]);
      if (isNaN(lat) || isNaN(lng)) continue;

      const name = props.name || props.street || props.city || q;
      const addrParts = [props.street, props.district, props.locality, props.city, props.county, props.state]
        .filter((v) => typeof v === 'string' && v.trim().length > 0 && v !== name);
      const uniqueAddr = Array.from(new Set(addrParts)).join(', ');

      out.push({
        name,
        address: uniqueAddr || 'Kabupaten Magetan, Jawa Timur',
        lat,
        lng,
        category: props.osm_value || props.osm_key || 'Tempat',
      });
    }
    return out;
  } catch {
    return [];
  }
}

// Engine 3: Nominatim OSM Resmi (prioritas wilayah Magetan / Indonesia)
async function fetchNominatim(
  q: string
): Promise<Array<{ name: string; address: string; lat: number; lng: number; category?: string }>> {
  try {
    const url = `https://nominatim.openstreetmap.org/search?format=json&q=${encodeURIComponent(
      q
    )}&countrycodes=id&viewbox=111.18,-7.52,111.60,-7.92&limit=5&addressdetails=1`;
    const res = await fetch(url, {
      headers: {
        'User-Agent': 'SGPLembeyan/1.1 (admin@bpplembeyan.id)',
        Accept: 'application/json',
      },
      signal: AbortSignal.timeout(3500),
    });
    const data = await res.json();
    if (!Array.isArray(data)) return [];

    return data
      .map((item: any) => ({
        name: item.name || String(item.display_name || q).split(',')[0],
        address: item.display_name || '',
        lat: parseFloat(item.lat),
        lng: parseFloat(item.lon),
        category: item.type || item.class || 'Wilayah',
      }))
      .filter((x) => !isNaN(x.lat) && !isNaN(x.lng));
  } catch {
    return [];
  }
}

export async function GET(request: Request) {
  try {
    const { searchParams } = new URL(request.url);
    const query = (searchParams.get('q') || '').trim();

    if (!query || query.length < 2) {
      return NextResponse.json({ success: true, results: [] });
    }

    // 0A. Cek apakah input berupa koordinat GPS langsung (misal "-7.7484, 111.3822")
    const directCoord = parseCoordinateInput(query);
    if (directCoord) {
      return NextResponse.json({
        success: true,
        results: [
          {
            id: `coord-${directCoord.lat}-${directCoord.lng}`,
            name: `Titik Koordinat (${directCoord.lat.toFixed(5)}, ${directCoord.lng.toFixed(5)})`,
            address: 'Koordinat GPS Langsung • Ketuk untuk menuju lokasi',
            lat: directCoord.lat,
            lng: directCoord.lng,
            source: 'Koordinat GPS',
            category: 'Koordinat',
            distanceKm: Number(haversineKm(LEMBEYAN_LAT, LEMBEYAN_LNG, directCoord.lat, directCoord.lng).toFixed(1)),
          },
        ],
      });
    }

    const results: GeocodeItem[] = [];
    const seen = new Set<string>();

    const addResult = (item: {
      name: string;
      address: string;
      lat: number;
      lng: number;
      source: string;
      category?: string;
    }) => {
      if (typeof item.lat !== 'number' || typeof item.lng !== 'number') return;
      if (isNaN(item.lat) || isNaN(item.lng)) return;
      const key = `${item.lat.toFixed(4)},${item.lng.toFixed(4)}`;
      if (!seen.has(key)) {
        seen.add(key);
        const dist = haversineKm(LEMBEYAN_LAT, LEMBEYAN_LNG, item.lat, item.lng);
        results.push({
          id: `${key}-${results.length}`,
          ...item,
          distanceKm: Number(dist.toFixed(1)),
        });
      }
    };

    const qLower = query.toLowerCase();

    // 0B. Cek POI / Tempat Lokal Unggulan Lembeyan (BPP, Pasar, Fotocopy Abadi Jaya, Kios, Desa)
    for (const poi of LEMBEYAN_POI_LIST) {
      const nameMatch =
        poi.name.toLowerCase().includes(qLower) || qLower.includes(poi.name.toLowerCase());
      const kwMatch = poi.keywords?.some((k) => qLower.includes(k) || k.includes(qLower));
      const addrMatch = poi.alamat.toLowerCase().includes(qLower);

      if (nameMatch || kwMatch || addrMatch) {
        addResult({
          name: poi.name,
          address: `${poi.kategori} • ${poi.alamat}`,
          lat: poi.lat,
          lng: poi.lng,
          source: 'Lokal Lembeyan',
          category: poi.kategori,
        });
      }
    }

    // 1. Jalankan pencarian paralel multi-engine (Google Maps Live + Photon Magetan POI + Nominatim)
    const cleanBaseQuery = query.replace(/\b(lembeyan|magetan)\b/gi, '').trim() || query;
    const googleVariants: string[] = [];
    if (!qLower.includes('lembeyan') && !qLower.includes('magetan')) {
      googleVariants.push(`${query} Lembeyan Magetan`);
      googleVariants.push(`${query} Magetan`);
    }
    googleVariants.push(query);

    const [googleBatches, photonLocal, photonBroad, nominatimLocal, nominatimDirect] = await Promise.all([
      Promise.all(googleVariants.map((v) => fetchGoogleMapsLive(v))),
      fetchPhotonPois(cleanBaseQuery, true),
      fetchPhotonPois(query, false),
      !qLower.includes('magetan') ? fetchNominatim(`${query} Magetan`) : Promise.resolve([]),
      fetchNominatim(query),
    ]);

    for (const list of googleBatches) {
      for (const item of list) {
        addResult({
          name: item.name,
          address: item.address || 'Lokasi Google Maps',
          lat: item.lat,
          lng: item.lng,
          source: 'Google Maps',
          category: 'Tempat / Toko',
        });
      }
    }

    for (const item of photonLocal) {
      addResult({
        name: item.name,
        address: item.address,
        lat: item.lat,
        lng: item.lng,
        source: 'Peta POI Magetan',
        category: item.category,
      });
    }

    for (const item of nominatimLocal) {
      addResult({
        name: item.name,
        address: item.address,
        lat: item.lat,
        lng: item.lng,
        source: 'Peta Wilayah Magetan',
        category: item.category,
      });
    }

    if (results.length < 6) {
      for (const item of [...photonBroad, ...nominatimDirect]) {
        addResult({
          name: item.name,
          address: item.address,
          lat: item.lat,
          lng: item.lng,
          source: 'Peta Indonesia',
          category: item.category,
        });
      }
    }

    // Urutkan hasil: Lokal Lembeyan & radius terdekat dari Lembeyan–Magetan (< 40 km) selalu paling atas!
    results.sort((a, b) => {
      const aLocal = a.source === 'Lokal Lembeyan' ? 0 : (a.distanceKm ?? 9999) <= 45 ? 1 : 2;
      const bLocal = b.source === 'Lokal Lembeyan' ? 0 : (b.distanceKm ?? 9999) <= 45 ? 1 : 2;
      if (aLocal !== bLocal) return aLocal - bLocal;
      return (a.distanceKm ?? 9999) - (b.distanceKm ?? 9999);
    });

    return NextResponse.json({
      success: true,
      results: results.slice(0, 12),
    });
  } catch (error: any) {
    return NextResponse.json(
      { success: false, error: error.message || 'Geocoding failed', results: [] },
      { status: 500 }
    );
  }
}
