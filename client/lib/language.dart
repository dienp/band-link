import 'package:flutter/widgets.dart';

extension BandLanguage on BuildContext {
  bool get vi => Localizations.localeOf(this).languageCode == 'vi';
  String tr(String text) => vi ? vietnamese[text] ?? text : text;

  String notice(String text) {
    if (!vi || text.isEmpty) return text;
    final exact = vietnamese[text];
    if (exact != null) return exact;
    const retry = ' Check your band before trying again.';
    if (text.endsWith(retry)) {
      return '${notice(text.substring(0, text.length - retry.length))} Kiểm tra lại vòng trước khi thử lại.';
    }
    if (text.startsWith('Installed ')) return 'Đã cài ${text.substring(10)}';
    if (text.startsWith('Removed ')) return 'Đã gỡ ${text.substring(8)}';
    if (text.startsWith('Sending ')) return 'Đang gửi ${text.substring(8)}';
    if (text.contains('Xiaomi')) {
      return 'Không đồng bộ được. Kiểm tra mạng, tài khoản và khu vực trong Mi Fitness rồi thử lại.';
    }
    if (RegExp(
      'keychain|secure storage|saved key',
      caseSensitive: false,
    ).hasMatch(text)) {
      return 'Không truy cập được khóa đã lưu. Hãy mở khóa thiết bị và thử lại.';
    }
    if (text.contains('unpair') || text.contains('pairing')) {
      return 'Chưa xác nhận được trạng thái ghép đôi. Hãy kiểm tra cài đặt Bluetooth.';
    }
    if (RegExp(
      'package|folder|file|rpk|build|MiB|ZIP',
      caseSensitive: false,
    ).hasMatch(text)) {
      return 'Không xử lý được tệp. Kiểm tra định dạng, dung lượng và quyền truy cập.';
    }
    if (text.endsWith('…')) return 'Đang kết nối với vòng…';
    return 'Không thể hoàn tất. Kiểm tra Bluetooth, bật sáng màn hình vòng rồi thử lại.';
  }
}

const vietnamese = {
  "Choose a .bin watch face.": "Chọn tệp mặt đồng hồ .bin.",
  "Choose a .rpk Quick App.": "Chọn tệp ứng dụng .rpk.",
  "Open Settings → Bluetooth & devices on your PC.":
      "Trên máy tính, mở Cài đặt → Bluetooth và thiết bị.",
  "Open Settings → Connected devices on your phone.":
      "Trên điện thoại, mở Cài đặt → Thiết bị đã kết nối.",
  "Allow Bluetooth for Band Link in Settings.":
      "Vào Cài đặt và cấp quyền Bluetooth cho Band Link.",
  "Check Windows Bluetooth settings. Low Energy unpairing wasn’t confirmed.": "Chưa xác nhận được việc hủy ghép đôi Bluetooth LE. Hãy kiểm tra cài đặt Bluetooth của Windows.",
  "Your band didn’t send a complete list. Check it again.":
      "Vòng chưa gửi đủ danh sách. Hãy kiểm tra lại.",
  "Your band sent an invalid storage reading. Check it again.":
      "Thông tin dung lượng không hợp lệ. Hãy kiểm tra lại vòng.",
  "Not enough free space. Remove an item first.":
      "Không đủ chỗ trống. Hãy gỡ một mục trước.",
  "Couldn’t read the list of paired bands. Open Bluetooth settings and try again.": "Không đọc được danh sách vòng đã ghép đôi. Hãy mở cài đặt Bluetooth rồi thử lại.",
  "Windows couldn’t confirm unpairing. Check Bluetooth settings for this band.": "Windows chưa xác nhận được việc hủy ghép đôi. Hãy kiểm tra vòng trong cài đặt Bluetooth.",
  "Choose a package up to 32 MiB.": "Chọn tệp không quá 32 MiB.",
  "Choose a file under 32 MiB.": "Chọn tệp không quá 32 MiB.",
  "Choose a Xiaomi watch face. Firmware is unsupported.":
      "Chọn mặt đồng hồ Xiaomi. Band Link không cài phần mềm hệ thống.",
  "Choose a Quick App for a 212-pixel watch display.":
      "Chọn ứng dụng dành cho màn hình rộng 212 pixel.",
  "Could not finish. Check Bluetooth access, pairing and the selected file.": "Không thể hoàn tất. Hãy kiểm tra quyền Bluetooth, trạng thái ghép đôi và tệp đã chọn.",
  "Band declined authentication.":
      "Vòng từ chối kết nối. Kiểm tra lại tài khoản hoặc khóa.",
  "Couldn’t open the folder picker.": "Không mở được cửa sổ chọn thư mục.",
  "Choose a folder containing build.py or package.json.":
      "Chọn thư mục chứa build.py hoặc package.json.",
  "Install npm for Vela builds or uv for Python builds.":
      "Cài npm cho dự án Vela hoặc uv cho dự án Python.",
  "Could not confirm removal. Unlock secure storage and try again.":
      "Chưa xác nhận được việc xóa khóa. Hãy mở khóa thiết bị rồi thử lại.",
  "Session interrupted. Wake the band, close other band apps and retry.": "Kết nối bị ngắt. Bật sáng màn hình vòng, đóng các ứng dụng khác đang kết nối rồi thử lại.",
  "Set up your band": "Kết nối vòng đeo tay",
  "Find your band": "Tìm vòng của bạn",
  "Your band": "Vòng của bạn",
  "Set up a new band": "Kết nối vòng mới",
  "Which band do you have?": "Bạn đang dùng vòng nào?",
  "Standard model only": "Chỉ hỗ trợ bản tiêu chuẩn",
  "Other Xiaomi bands": "Các mẫu vòng Xiaomi khác",
  "Huawei bands": "Vòng đeo tay Huawei",
  "Not supported yet": "Chưa hỗ trợ",
  "Ready to install on your band.": "Sẵn sàng cài đặt trên vòng của bạn.",
  "New Xiaomi Smart Band 11": "Kết nối Xiaomi Smart Band 11 mới",
  "Connect your account": "Kết nối tài khoản",
  "Verify your band": "Xác minh vòng của bạn",
  "No band found. Wake it and try again, or choose Set up a new band.": "Chưa tìm thấy vòng. Hãy bật sáng màn hình vòng rồi thử lại hoặc chọn Kết nối vòng mới.",
  "Wake your band and keep it nearby. If you haven’t paired it yet, choose Set up a new band.": "Bật sáng màn hình vòng và để vòng ở gần. Nếu chưa ghép đôi, hãy chọn Kết nối vòng mới.",
  "Only the standard Xiaomi Smart Band 11 works with Band Link today. Other Xiaomi models and Huawei bands are planned.": "Hiện Band Link chỉ hỗ trợ Xiaomi Smart Band 11 bản tiêu chuẩn. Các mẫu Xiaomi khác và vòng Huawei nằm trong kế hoạch hỗ trợ.",
  "Find my band": "Tìm vòng đeo tay",
  "Use your Mi Fitness account": "Đăng nhập bằng tài khoản Mi Fitness",
  "Check the connection": "Kiểm tra kết nối",
  "Choose the region you use in Mi Fitness. Approve the sign-in, then return here. Already have a key? Use Advanced.": "Chọn đúng khu vực như trong Mi Fitness. Xác nhận đăng nhập rồi quay lại đây. Nếu đã có khóa, hãy vào mục Nâng cao.",
  "Wake your band. We’ll check your access and read what’s installed. Nothing will be installed or removed.": "Bật sáng màn hình vòng. Band Link sẽ kiểm tra kết nối và xem danh sách đã cài. Ứng dụng sẽ không cài hay xóa gì.",
  "Open Bluetooth settings": "Mở cài đặt Bluetooth",
  "Connecting your band": "Cách kết nối vòng",
  "Sign in once": "Đăng nhập lần đầu",
  "Use the same Xiaomi account and region you use in Mi Fitness. Band Link saves the verified key on this device unless you turn off saving. You can also enter a key under Advanced.": "Dùng tài khoản Xiaomi và khu vực như trong Mi Fitness. Nếu bật Ghi nhớ vòng này, khóa sẽ được lưu trên thiết bị sau khi xác minh. Bạn cũng có thể nhập khóa trong mục Nâng cao.",
  "If it doesn’t answer": "Khi vòng không phản hồi",
  "Close other band apps and try again. If needed, restart the band without resetting or unbinding it.": "Đóng các ứng dụng khác đang kết nối với vòng rồi thử lại. Nếu cần, hãy khởi động lại vòng. Đừng đặt lại vòng hoặc hủy liên kết với Mi Fitness.",
  "Sign in with the same Xiaomi account you use in Mi Fitness.":
      "Đăng nhập bằng tài khoản Xiaomi bạn dùng trong Mi Fitness.",
  "Wake your band and keep it nearby to see your apps and watch faces.":
      "Để vòng ở gần và bật sáng màn hình để xem ứng dụng và mặt đồng hồ.",
  "Turn Bluetooth on.": "Hãy bật Bluetooth.",
  "Choose the band you want to use.": "Chọn vòng bạn muốn dùng.",
  "We found more than one compatible band. Choose yours to continue.": "Đã tìm thấy nhiều vòng tương thích. Hãy chọn vòng của bạn để tiếp tục.",
  "Choose your band": "Chọn vòng của bạn",
  "Bluetooth device": "Thiết bị Bluetooth",
  "Sync with Xiaomi": "Đồng bộ với Xiaomi",
  "Band selected": "Đã chọn vòng",
  "Band checked": "Đã kiểm tra vòng",
  "Saved on this device": "Đã lưu trên thiết bị này",
  "Check band": "Kiểm tra vòng",
  "See what’s installed": "Xem mục đã cài",
  "More setup options": "Cách kết nối khác",
  "Remember this band": "Ghi nhớ vòng này",
  "My band": "Vòng của tôi",
  "Add to your band": "Cài thêm cho vòng",
  "Choose a file to preview it before installing.":
      "Chọn tệp để xem trước khi cài.",
  "Watch face": "Mặt đồng hồ",
  "Quick App": "Ứng dụng nhanh",
  "Choose an .rpk file": "Chọn tệp .rpk",
  "Choose a .bin file": "Chọn tệp .bin",
  "On your band": "Đã cài trên vòng",
  "Tap an item for details and removal options.":
      "Chọn một mục để xem chi tiết hoặc gỡ.",
  "No Quick Apps installed yet.": "Chưa có ứng dụng nhanh nào.",
  "No watch faces found.": "Không tìm thấy mặt đồng hồ.",
  "Active": "Đang dùng",
  "Remove from band": "Gỡ khỏi vòng",
  "Review file": "Xem trước",
  "Advanced": "Nâng cao",
  "Help": "Trợ giúp",
  "Back": "Quay lại",
  "Change band": "Đổi vòng",
  "Change file": "Đổi tệp",
  "Refresh": "Cập nhật",
  "Details": "Chi tiết",
  "File details": "Chi tiết tệp",
  "There isn’t enough space. Choose a smaller file.":
      "Không đủ chỗ trống. Hãy chọn tệp nhỏ hơn.",
  "This will replace the version on your band.":
      "Bản này sẽ thay thế bản đang có trên vòng.",
  "This replaces the version on your band.":
      "Bản này sẽ thay thế bản đang có trên vòng.",
  "This adds a new item to your band.": "Bạn sắp cài một mục mới lên vòng.",
  "Install Quick App": "Cài ứng dụng",
  "Install watch face": "Cài mặt đồng hồ",
  "Install": "Cài đặt",
  "Any data saved by this app on your band may be lost.":
      "Dữ liệu ứng dụng đã lưu trên vòng có thể bị mất.",
  "You’ll need the original file or a download to reinstall it.":
      "Để cài lại, bạn cần tệp gốc hoặc phải tải lại.",
  "Remove": "Gỡ",
  "Done": "Xong",
  "Cancel": "Hủy",
  "Continue": "Tiếp tục",
  "Try again": "Thử lại",
  "Retry connection": "Kết nối lại",
  "Choose a Bluetooth device": "Chọn thiết bị Bluetooth",
  "Retry storage": "Thử truy cập lại",
  "Band access": "Quyền truy cập vòng",
  "Get the key for this band from your Mi Fitness account.":
      "Lấy khóa của vòng từ tài khoản Mi Fitness.",
  "Manual setup": "Kết nối thủ công",
  "Use this if you already have a key for your band. Keep it private.":
      "Nếu đã có khóa của vòng, hãy nhập vào đây. Đừng chia sẻ khóa với ai.",
  "32 hexadecimal characters": "32 ký tự từ 0–9 và A–F",
  "Forget key": "Xóa khóa",
  "Remove the saved key on this device. Bluetooth pairing stays in place.": "Xóa khóa đã lưu trên thiết bị này. Vòng vẫn được ghép đôi qua Bluetooth.",
  "Enter key manually": "Nhập khóa thủ công",
  "Use saved key": "Dùng khóa đã lưu",
  "Save AuthKey on this device": "Lưu khóa trên thiết bị này",
  "Remember this band in secure storage.":
      "Lưu khóa của vòng vào bộ nhớ bảo mật.",
  "Disconnect": "Ngắt kết nối",
  "Clear this session. Saved keys and pairing stay in place.":
      "Kết thúc phiên này. Khóa và ghép đôi Bluetooth vẫn được giữ lại.",
  "Unpair band": "Hủy ghép đôi",
  "Remove the Bluetooth pairing. Your saved key stays on this device.":
      "Hủy ghép đôi Bluetooth. Khóa đã lưu vẫn còn trên thiết bị này.",
  "Developer tools": "Công cụ phát triển",
  "Build project": "Tạo bản cài đặt",
  "Open a Quick App or watch face project folder.":
      "Mở thư mục dự án ứng dụng nhanh hoặc mặt đồng hồ.",
  "Back to my band": "Quay lại màn hình chính",
  "Back to file": "Quay lại tệp",
  "Replace saved AuthKey?": "Thay khóa đã lưu?",
  "The band verified the new key. Replace the previous key in secure storage on this device?": "Vòng đã xác nhận khóa mới. Bạn muốn thay khóa cũ đã lưu trên thiết bị này không?",
  "Replace": "Thay khóa",
  "Forget this AuthKey?": "Xóa khóa đã lưu?",
  "Forget": "Xóa",
  "Build project?": "Tạo bản cài đặt?",
  "Build": "Tạo",
  "Your band didn’t answer": "Vòng chưa phản hồi",
  "Unpair this band?": "Hủy ghép đôi với vòng này?",
  "Unpair in Bluetooth settings": "Hủy ghép đôi trong cài đặt Bluetooth",
  "Unpair": "Hủy ghép đôi",
  "Open settings": "Mở cài đặt",
  "I’ve unpaired": "Đã hủy ghép đôi",
  "Finished in settings?": "Bạn đã hủy ghép đôi chưa?",
  "After unpairing your band in Bluetooth settings, clear this session in Band Link.": "Sau khi hủy ghép đôi trong phần Bluetooth, hãy kết thúc phiên trong Band Link.",
  "Low Energy pairings": "Ghép đôi Bluetooth LE",
  "Check for a second Windows pairing if your band won’t connect.": "Nếu không kết nối được, hãy kiểm tra xem Windows còn lưu kết nối Bluetooth LE không.",
  "A band can have two Bluetooth addresses. Only remove an entry you recognize.": "Một vòng có thể có hai địa chỉ Bluetooth. Chỉ hủy ghép đôi với thiết bị bạn nhận ra.",
  "Unpair Low Energy connection?": "Hủy ghép đôi Bluetooth LE?",
  "This removes only this Windows pairing. Your saved key stays on this device.": "Chỉ ghép đôi này trên Windows bị xóa. Khóa đã lưu vẫn còn trên thiết bị.",
  "Match your band": "Chọn đúng vòng",
  "Looking up your Mi Fitness devices…": "Đang tìm thiết bị trong Mi Fitness…",
  "Requesting a code from Xiaomi…": "Đang lấy mã từ Xiaomi…",
  "Approve this sign-in with Xiaomi. Return here after approval.":
      "Xác nhận đăng nhập với Xiaomi rồi quay lại đây.",
  "Open Xiaomi sign-in": "Đăng nhập với Xiaomi",
  "Could not open the link. Use the QR code instead.":
      "Không mở được liên kết. Hãy quét mã QR.",
  "Or scan with Xiaomi Account on another device.":
      "Hoặc dùng Tài khoản Xiaomi trên thiết bị khác để quét mã.",
  "Xiaomi sign-in QR code": "Mã QR đăng nhập Xiaomi",
  "Keep this code private. Only approve a request you started.":
      "Không chia sẻ mã này. Chỉ xác nhận nếu chính bạn yêu cầu đăng nhập.",
  "Use the Xiaomi account linked to your band in Mi Fitness. Band Link gets your band’s key without saving your Xiaomi login.": "Dùng tài khoản Xiaomi đã liên kết với vòng trong Mi Fitness. Band Link lấy khóa của vòng và không lưu thông tin đăng nhập.",
  "Mi Fitness region": "Khu vực trong Mi Fitness",
  "Choose the same region as in Mi Fitness. You may need a second device to scan a QR code.": "Chọn đúng khu vực như trong Mi Fitness. Bạn có thể cần một thiết bị khác để quét mã QR.",
  "Southeast Asia · Vietnam": "Đông Nam Á · Việt Nam",
  "Mainland China": "Trung Quốc đại lục",
  "Europe": "Châu Âu",
  "Americas": "Châu Mỹ",
  "India": "Ấn Độ",
  "Russia": "Nga",
  "Checking secure storage…": "Đang kiểm tra khóa đã lưu…",
  "Looking for paired bands…": "Đang tìm vòng đã ghép đôi…",
  "Finding paired devices…": "Đang tìm thiết bị đã ghép đôi…",
  "Scanning for nearby bands…": "Đang tìm vòng ở gần…",
  "Opening Bluetooth settings…": "Đang mở cài đặt Bluetooth…",
  "Checking Bluetooth pairing…": "Đang kiểm tra ghép đôi Bluetooth…",
  "The band didn’t start the connection. Wake it and try again.": "Vòng chưa phản hồi. Bật sáng màn hình vòng rồi thử lại.",
  "Reconnecting… Wake the band if it’s asleep.": "Đang kết nối lại… Hãy bật sáng màn hình vòng.",
  "Check Bluetooth access": "Kiểm tra quyền truy cập Bluetooth",
  "Connecting…": "Đang kết nối…",
  "Connecting to your band…": "Đang kết nối với vòng…",
  "Checking your band…": "Đang kiểm tra vòng…",
  "Checking apps and watch faces…":
      "Đang đọc danh sách ứng dụng và mặt đồng hồ…",
  "Verifying the Xiaomi key…": "Đang xác minh khóa từ Xiaomi…",
  "Reconnecting to verify the Xiaomi key…":
      "Đang kết nối lại để xác minh khóa…",
  "Opening package…": "Đang mở tệp…",
  "Building project…": "Đang tạo bản cài đặt…",
  "Build ready for review.": "Bản cài đặt đã sẵn sàng để xem trước.",
  "Preparing the band…": "Đang chuẩn bị cài đặt…",
  "Reading storage…": "Đang kiểm tra dung lượng…",
  "Waiting for installation confirmation…": "Đang chờ vòng xác nhận cài đặt…",
  "Checking the item on your band…": "Đang kiểm tra lại trên vòng…",
  "Removing Quick App…": "Đang gỡ ứng dụng…",
  "Removing watch face…": "Đang gỡ mặt đồng hồ…",
  "Checking what’s installed and the space available…":
      "Đang cập nhật danh sách và dung lượng trống…",
  "Saving AuthKey…": "Đang lưu khóa…",
  "Removing saved key…": "Đang xóa khóa…",
  "AuthKey removed from this device.": "Đã xóa khóa khỏi thiết bị này.",
  "Using the verified key for this session. Saved key unchanged.":
      "Đang dùng khóa mới cho phiên này. Khóa đã lưu vẫn giữ nguyên.",
  "This device will remember your band.":
      "Thiết bị này đã ghi nhớ vòng của bạn.",
  "Band verified. Could not confirm saving the key. You can still use this session.": "Đã kết nối với vòng nhưng chưa lưu được khóa. Bạn vẫn có thể dùng phiên này.",
  "Your saved key is up to date.": "Khóa đã lưu vẫn dùng được.",
  "Band checked for this session only.":
      "Đã kiểm tra vòng. Khóa chỉ được dùng trong phiên này.",
  "Verification cancelled. Your existing key is unchanged.":
      "Đã hủy xác minh. Khóa cũ vẫn giữ nguyên.",
  "Windows removed the main pairing. Check Advanced → Low Energy pairings for a second entry.": "Windows đã xóa ghép đôi chính. Vào Nâng cao → Ghép đôi Bluetooth LE để kiểm tra kết nối còn lại.",
  "Band selection cleared.": "Đã bỏ chọn vòng.",
  "No Low Energy band pairings found.":
      "Không có vòng nào được ghép đôi qua Bluetooth LE.",
  "Low Energy pairing removed.": "Đã hủy ghép đôi Bluetooth LE.",
  "Couldn’t check paired bands. Turn on Bluetooth and try again.":
      "Không tìm được danh sách vòng đã ghép đôi. Bật Bluetooth rồi thử lại.",
  "Allow Nearby devices in Android settings.":
      "Hãy cấp quyền Thiết bị ở gần trong cài đặt Android.",
  "Timed out. Wake the band and disconnect any other companion.": "Vòng không phản hồi. Bật sáng màn hình vòng, đóng các ứng dụng khác đang kết nối rồi thử lại.",
  "Your band didn’t answer. Wake it, move it closer and try again.":
      "Vòng chưa phản hồi. Bật sáng màn hình vòng, đưa lại gần rồi thử lại.",
  "This key didn’t work. Check your Xiaomi account or use another key in Advanced.": "Khóa không khớp. Kiểm tra tài khoản Xiaomi hoặc nhập khóa khác trong mục Nâng cao.",
  "Check the key. It needs 32 letters or numbers, using only 0–9 and A–F.":
      "Khóa phải có 32 ký tự, chỉ gồm các số 0–9 và chữ A–F.",
  "Secure storage unavailable": "Không truy cập được bộ nhớ bảo mật",
  "Switch to another face on your band before removing this one.": "Hãy đổi mặt đồng hồ trên vòng rồi cập nhật danh sách trước khi gỡ mặt này.",
  "Your band protects this item from removal.":
      "Vòng không cho phép gỡ mục này.",
  "Your band didn’t provide enough information for safe removal.":
      "Vòng chưa cung cấp đủ thông tin để gỡ mục này an toàn.",
  "Check your band again to identify this item.":
      "Hãy kiểm tra lại vòng để xác định đúng mục này.",
  "This item changed. Check your band again.":
      "Mục này đã thay đổi. Hãy kiểm tra lại vòng.",
  "Your band still lists this item.": "Mục này vẫn còn trên vòng.",
  "Your band didn’t confirm watch face removal.":
      "Vòng chưa xác nhận đã gỡ mặt đồng hồ.",
  "Couldn’t verify the remaining items.":
      "Chưa xác minh được danh sách còn lại.",
  "Insufficient free space.": "Vòng không còn đủ dung lượng.",
  "Insufficient space": "Không đủ dung lượng",
  "Low battery": "Pin yếu",
  "Band is busy": "Vòng đang bận",
  "Unsupported package": "Vòng không hỗ trợ tệp này",
  "Check the file and your access to it.":
      "Kiểm tra xem bạn có thể mở tệp này không.",
  "Invalid package. Rebuild it or choose another file.":
      "Tệp không hợp lệ. Hãy tạo lại hoặc chọn tệp khác.",
  "Open a .bin watch face or .rpk Quick App.":
      "Chọn mặt đồng hồ .bin hoặc ứng dụng nhanh .rpk.",
  "Choose a built Vela watch RPK with a certificate.":
      "Chọn tệp RPK dành cho đồng hồ Vela có chứng chỉ.",
  "Expected a 212 × 520 Band 11 watch face with a raw preview.":
      "Cần mặt đồng hồ Band 11 cỡ 212 × 520 có ảnh xem trước chưa nén.",
  "The Xiaomi code expired. Start a new sign-in.":
      "Mã Xiaomi đã hết hạn. Vui lòng đăng nhập lại.",
  "Xiaomi did not respond in time. Please retry.":
      "Xiaomi chưa phản hồi. Hãy thử lại.",
  "Could not reach Xiaomi. Check the connection or enter a key manually.":
      "Không kết nối được với Xiaomi. Kiểm tra mạng hoặc nhập khóa thủ công.",
  "Xiaomi sign-in was declined or expired.":
      "Yêu cầu đăng nhập Xiaomi đã bị từ chối hoặc hết hạn.",
  "Xiaomi declined device sync. Check the Mi Fitness region and retry.":
      "Xiaomi từ chối đồng bộ. Kiểm tra khu vực trong Mi Fitness rồi thử lại.",
  "No devices returned. Check your Mi Fitness account and region.": "Không tìm thấy thiết bị. Hãy kiểm tra tài khoản và khu vực trong Mi Fitness.",
  "The selected band is missing. Check your Mi Fitness region and account.":
      "Không tìm thấy vòng đã chọn. Kiểm tra khu vực và tài khoản Mi Fitness.",
  "Xiaomi listed the device without a usable AuthKey. Your existing key is unchanged. Use manual entry.": "Xiaomi không trả về khóa dùng được. Khóa cũ vẫn giữ nguyên. Hãy nhập khóa thủ công.",
  "Xiaomi declined the regional device request. Check your Mi Fitness region.":
      "Xiaomi từ chối yêu cầu. Hãy kiểm tra khu vực trong Mi Fitness.",
  "Xiaomi did not authorize Mi Fitness sync.":
      "Xiaomi chưa cho phép đồng bộ với Mi Fitness.",
  "Start on your band": "Trên vòng đeo tay",
  "Settings → System → Connect to a new phone":
      "Cài đặt → Hệ thống → Kết nối với điện thoại mới",
  "Leave the pairing screen open. On this PC, select Add device → Bluetooth, then choose your band.": "Giữ nguyên màn hình ghép đôi trên vòng. Trên máy tính, chọn Thêm thiết bị → Bluetooth, rồi chọn vòng của bạn.",
  "Leave the pairing screen open. In Bluetooth settings on your phone, tap Pair new device and choose your band.": "Giữ nguyên màn hình ghép đôi trên vòng. Trong cài đặt Bluetooth của điện thoại, chọn Ghép đôi thiết bị mới rồi chọn vòng của bạn.",
  "Leave the pairing screen open. Turn on Bluetooth, tap Find my band and allow Bluetooth access when asked.": "Giữ nguyên màn hình ghép đôi trên vòng. Bật Bluetooth, nhấn Tìm vòng đeo tay và cấp quyền Bluetooth khi được hỏi.",
  "Pair over Bluetooth": "Ghép đôi qua Bluetooth",
  "Confirm the pairing request on the band if prompted. Then return here and tap Find my band.": "Xác nhận trên vòng nếu có yêu cầu ghép đôi. Sau đó, quay lại đây và nhấn Tìm vòng đeo tay.",
  "Select your band in the list and confirm the pairing request if prompted.":
      "Chọn vòng trong danh sách và xác nhận ghép đôi nếu được hỏi.",
  "If your band isn’t paired yet": "Nếu bạn chưa ghép đôi vòng",
  "On your band, open": "Trên vòng, mở",
  "Confirm the pairing request if prompted. If you’re already paired, skip these steps and tap Find my band.": "Xác nhận ghép đôi nếu được hỏi. Nếu đã ghép đôi, hãy bỏ qua các bước này và nhấn Tìm vòng đeo tay.",
  "Finish pairing": "Hoàn tất ghép đôi",
  "Choose your band in Bluetooth settings. Confirm pairing if prompted, then tap Find my band here.": "Chọn vòng của bạn trong cài đặt Bluetooth. Xác nhận ghép đôi nếu được hỏi, rồi quay lại đây và nhấn Tìm vòng đeo tay.",
  "Already paired?": "Đã ghép đôi?",
  "No paired band found. Check that the band is waiting for pairing, then add it in Bluetooth settings.": "Chưa tìm thấy vòng đã ghép đôi. Hãy kiểm tra xem vòng có đang chờ ghép đôi không, rồi thêm vòng trong cài đặt Bluetooth.",
  "No band found. Keep the pairing screen open and allow Bluetooth access for Band Link.": "Chưa tìm thấy vòng. Hãy giữ nguyên màn hình ghép đôi và cấp quyền Bluetooth cho Band Link.",
};
