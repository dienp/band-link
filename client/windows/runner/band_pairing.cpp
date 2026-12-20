#include <winrt/Windows.Devices.Bluetooth.h>
#include <winrt/Windows.Devices.Enumeration.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <cwchar>
#include <string>

using namespace winrt;
using namespace Windows::Devices::Bluetooth;
using namespace Windows::Devices::Enumeration;

namespace {
struct Apartment {
  Apartment() { init_apartment(apartment_type::multi_threaded); }
  ~Apartment() { uninit_apartment(); }
};

constexpr auto kAddress = L"System.Devices.Aep.DeviceAddress";

auto PairedEndpoints(bool le = true) {
  auto props = single_threaded_vector<hstring>();
  props.Append(kAddress);
  return DeviceInformation::FindAllAsync(
      le ? BluetoothLEDevice::GetDeviceSelectorFromPairingState(true)
         : BluetoothDevice::GetDeviceSelectorFromPairingState(true), props,
      DeviceInformationKind::AssociationEndpoint).get();
}

hstring Address(DeviceInformation const& info) {
  auto props = info.Properties();
  return props.HasKey(kAddress) ? unbox_value_or<hstring>(props.Lookup(kAddress), L"") : hstring{};
}
}

// Both calls run off the UI thread. Keep Classic and LE addresses separate.
// Length-prefixed strings avoid delimiters or commands derived from names.
static int ListPaired(wchar_t* output, int capacity, bool le) noexcept {
  try {
    Apartment apartment;
    int used = 0;
    for (auto const& device : PairedEndpoints(le)) {
      if (!device.Pairing().IsPaired()) continue;
      auto address = Address(device);
      auto name = device.Name();
      if (address.empty() || name.empty()) continue;
      for (auto const& value : {address, name}) {
        if (value.size() > 65535 || used + 1 + value.size() > static_cast<unsigned>(capacity)) return -1;
        output[used++] = static_cast<wchar_t>(value.size());
        std::wmemcpy(output + used, value.c_str(), value.size());
        used += static_cast<int>(value.size());
      }
    }
    return used;
  } catch (...) { return -1; }
}

extern "C" __declspec(dllexport) int ListPairedLE(wchar_t* output, int capacity) noexcept {
  return ListPaired(output, capacity, true);
}

extern "C" __declspec(dllexport) int ListPairedClassic(wchar_t* output, int capacity) noexcept {
  return ListPaired(output, capacity, false);
}

extern "C" __declspec(dllexport) int UnpairSelectedLE(
    wchar_t const* address, wchar_t const* name) noexcept {
  try {
    Apartment apartment;
    DeviceInformation selected{nullptr};
    for (auto const& device : PairedEndpoints()) {
      if (!device.Pairing().IsPaired() || _wcsicmp(address, Address(device).c_str()) != 0 ||
          device.Name() != hstring{name}) continue;
      if (selected) return -1;
      selected = device;
    }
    if (!selected) return -1;
    auto result = selected.Pairing().UnpairAsync().get();
    return result.Status() == DeviceUnpairingResultStatus::Unpaired ? 0 : -1;
  } catch (...) { return -1; }
}
