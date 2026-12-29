extends RefCounted
## 一桌的成员与匹配批次。座位编号与对局引擎一致，匹配结果只能填充本次的空位。
const NAMES := ["洋洋", "未央", "阿杰"]
const IDS := ["603331", "402585", "318702"]


class Member:
	var id: String
	var name: String
	var bot: bool

	func _init(player_id: String, display_name: String, is_bot := false) -> void:
		id = player_id
		name = display_name
		bot = is_bot


var seats: Array[Member] = []
var bot_names := NAMES.duplicate()
var matching := false
var _before: Array[Member] = []
var _ticket := 0


func _init() -> void:
	seats.resize(Rules.SEATS)
	seats[Rules.ME] = Member.new(IDS[Rules.ME], NAMES[Rules.ME])


func count() -> int:
	return Rules.SEATS - seats.count(null)


func join(seat: int, member: Member) -> bool:
	if matching or not _available(seat, member):
		return false
	seats[seat] = member
	return true


func _available(seat: int, member: Member) -> bool:
	if seat < 0 or seat >= Rules.SEATS or seats[seat] != null or member == null or member.id.is_empty():
		return false
	for other in seats:
		if other != null and other.id == member.id:
			return false
	return true


func begin_match() -> int:
	if matching:
		return -1
	_ticket += 1
	_before = seats.duplicate()
	matching = true
	return _ticket


func accept_match(ticket: int, seat: int, member: Member) -> bool:
	if not matching or ticket != _ticket or not _available(seat, member):
		return false
	seats[seat] = member
	return true


func reset_match() -> void:
	if matching:
		seats = _before
		_before = []
		matching = false


## 本地匹配器按顺序补人机。联网时可以用服务端回调调用同一个 accept_match。
class LocalMatcher:
	var _ticket: int
	var _delay := 0.55

	func _init(ticket: int) -> void:
		_ticket = ticket

	func advance(room, delta: float) -> void:
		_delay -= delta
		for seat in [Rules.OPP2, Rules.OPP]:
			if _delay > 0.0:
				break
			if room.seats[seat] == null:
				room.accept_match(_ticket, seat, Member.new(IDS[seat], room.bot_names[seat], true))
				_delay += 0.62
