import { MembersOnly } from '../session/members-only';
import { Placeholder } from '../ui/placeholder';

// The posting flow arrives in APP-33. Members only, however the screen is opened.
export default function PostScreen() {
  return (
    <MembersOnly action="post" href="/post">
      <Placeholder title="New post" note="The posting flow arrives in APP-33." />
    </MembersOnly>
  );
}
