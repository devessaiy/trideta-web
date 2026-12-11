// Material Icons (round set), the same family as Flutter's Icons.*_rounded.
import arrow_back from '@material-design-icons/svg/round/arrow_back.svg';
import keyboard_arrow_down from '@material-design-icons/svg/round/keyboard_arrow_down.svg';
import notifications_none from '@material-design-icons/svg/round/notifications_none.svg';
import calendar_month from '@material-design-icons/svg/round/calendar_month.svg';
import people_alt from '@material-design-icons/svg/round/people_alt.svg';
import edit_document from '@material-design-icons/svg/round/edit_note.svg';
import psychology from '@material-design-icons/svg/round/psychology.svg';
import event from '@material-design-icons/svg/round/event.svg';
import schedule from '@material-design-icons/svg/round/schedule.svg';
import class_ from '@material-design-icons/svg/round/class.svg';
import menu_book from '@material-design-icons/svg/round/menu_book.svg';
import edit_note from '@material-design-icons/svg/round/edit_note.svg';
import save from '@material-design-icons/svg/round/save.svg';
import check from '@material-design-icons/svg/round/check.svg';
import fingerprint from '@material-design-icons/svg/round/fingerprint.svg';
import lock from '@material-design-icons/svg/round/lock.svg';
import wifi_off from '@material-design-icons/svg/round/wifi_off.svg';
import cloud_done from '@material-design-icons/svg/round/cloud_done.svg';
import phone_android from '@material-design-icons/svg/round/phone_android.svg';
import signal from '@material-design-icons/svg/round/signal_cellular_alt.svg';
import wifi from '@material-design-icons/svg/round/wifi.svg';
import battery from '@material-design-icons/svg/round/battery_full.svg';
import school from '@material-design-icons/svg/round/school.svg';
import qr_code from '@material-design-icons/svg/round/qr_code.svg';
import how_to_reg from '@material-design-icons/svg/round/how_to_reg.svg';
import check_circle from '@material-design-icons/svg/round/check_circle.svg';
import insights from '@material-design-icons/svg/round/insights.svg';
import note_add from '@material-design-icons/svg/round/note_add.svg';
import send from '@material-design-icons/svg/round/send.svg';
import picture_as_pdf from '@material-design-icons/svg/round/picture_as_pdf.svg';
import attach_file from '@material-design-icons/svg/round/attach_file.svg';
import chevron_right from '@material-design-icons/svg/round/chevron_right.svg';
import quiz from '@material-design-icons/svg/round/quiz.svg';
import done_all from '@material-design-icons/svg/round/done_all.svg';
import autorenew from '@material-design-icons/svg/round/autorenew.svg';
import delete_outline from '@material-design-icons/svg/round/delete_outline.svg';
import undo from '@material-design-icons/svg/round/undo.svg';
import swap_horiz from '@material-design-icons/svg/round/swap_horiz.svg';
import verified from '@material-design-icons/svg/round/verified.svg';
import comment from '@material-design-icons/svg/round/comment.svg';
import folder_open from '@material-design-icons/svg/round/folder_open.svg';
import download from '@material-design-icons/svg/round/download.svg';
import hourglass_top from '@material-design-icons/svg/round/hourglass_top.svg';
import info from '@material-design-icons/svg/round/info.svg';
import people_outline from '@material-design-icons/svg/round/people_outline.svg';

export const ICONS = {
  arrow_back,
  keyboard_arrow_down,
  notifications_none,
  calendar_month,
  people_alt,
  edit_document,
  psychology,
  event,
  schedule,
  class: class_,
  menu_book,
  edit_note,
  save,
  check,
  fingerprint,
  lock,
  wifi_off,
  cloud_done,
  phone_android,
  signal,
  wifi,
  battery,
  school,
  qr_code,
  how_to_reg,
  check_circle,
  insights,
  note_add,
  send,
  picture_as_pdf,
  attach_file,
  chevron_right,
  quiz,
  done_all,
  autorenew,
  delete_outline,
  undo,
  swap_horiz,
  verified,
  comment,
  folder_open,
  download,
  hourglass_top,
  info,
  people_outline,
} as const;

export type IconName = keyof typeof ICONS;
