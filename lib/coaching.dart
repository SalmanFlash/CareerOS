import 'plan.dart';

/// Deterministic, device-local guidance. No model, network or record mutation.
class StepHelp {
  const StepHelp(this.what, this.why, this.how, this.learn, this.next);
  final Words what, why, how, learn, next;
}

StepHelp helpFor(Mission mission) {
  final step = mission.step;
  final Words why;
  final List<Words> how;
  final Words learn;
  if (mission.campus.isNotEmpty) {
    why = (
      'Asli notice verify karne se ghalat deadline ya ghair-zaroori kaam se bach sakte ho.',
      'Checking the original notice helps avoid a wrong deadline or unnecessary work.',
    );
    how = [
      (
        'Sender, requested action aur exact date/time asli email mein dekho. Jo unclear ho notes mein sawal likho; guessed date confirm mat karo.',
        'Check the sender, requested action and exact date/time in the original email. Write a question for anything unclear; do not confirm a guessed date.',
      ),
      (
        'Kaam ko paanch minute ke pehle action mein todo: ek document kholo ya zaroori information ki list banao. Private details sirf apne local notes mein rakho.',
        'Choose a five-minute first action: open one document or list the information you need. Keep private details in your local notes.',
      ),
      (
        'Asli notice ke saath apna nateeja milao. Jo kaam baqi ho woh likho; sirf haqeeqat mein hua action complete mark karo.',
        'Compare your result with the original notice. Record anything remaining; mark complete only the action you actually finished.',
      ),
    ];
    learn = (
      'Kis source ne deadline ya action confirm kiya? Ek line apne notes mein likho.',
      'Which source confirmed the deadline or action? Write one line in your notes.',
    );
  } else if (mission.isGrowth) {
    final key = mission.workflowKey;
    why = _growthWhy[key]!;
    how = _growthHow[key]!;
    learn = (
      'Ek faisla likho jo tum khud explain kar sakte ho, aur uska asal saboot.',
      'Record one decision you can explain yourself and the evidence behind it.',
    );
  } else if (mission.demo) {
    why = (
      'Ye practice mission hai. Chhota, sachcha example real application ki tayyari mein madad deta hai.',
      'This is a practice mission. A small, truthful example helps prepare for a real application.',
    );
    how = mission.id == 'demo0'
        ? [
            (
              'Ek requirement chuno jo tumhari current skill se judi ho. Agar listing nahi hai toh practice skill ko example label karo.',
              'Choose one requirement related to your current skills. Without a listing, label your chosen skill as a practice example.',
            ),
            (
              'Ek apna project chuno aur apna exact contribution likho. Team ka poora kaam apne naam mat karo.',
              'Choose one of your projects and describe your exact contribution. Do not claim the whole team effort as your own.',
            ),
            (
              'Ek line mein action, tool aur observed result likho. Sirf measured number use karo; number maloom na ho toh invent mat karo.',
              'Write one line with your action, tool and observed result. Use only measured numbers; do not invent a metric.',
            ),
          ]
        : [
            (
              'Ek course se chhota research sawal chuno. Abhi solution claim karna zaroori nahi.',
              'Choose a narrow research question from one course. You do not need to claim a solution.',
            ),
            (
              'Us sawal se related apne course ya project ka ek concept likho.',
              'Note one concept from your course or project related to that question.',
            ),
            (
              'Teen jumlay likho: sawal kya hai, kyun interesting hai, aur pehla reading ya experiment kya hoga.',
              'Write three sentences: the question, why it interests you, and the first reading or experiment.',
            ),
          ];
    learn = (
      'Kya tum apna example bina draft parhe explain kar sakte ho?',
      'Can you explain your example without reading the draft?',
    );
  } else {
    why = (
      'Pehle requirements check karne se waqt bachta hai aur application ka agla action clear hota hai.',
      'Checking requirements first saves time and makes the next application action clear.',
    );
    how = [
      (
        'Asli listing mein degree, semesters, nationality, location aur work authorization dekho. Remote ka matlab worldwide eligibility nahi. Missing shart ko unknown likho.',
        'Check degree, semesters, nationality, location and work authorization in the original listing. Remote does not mean worldwide eligibility. Mark missing requirements unknown.',
      ),
      (
        'Required documents aur exact closing date/timezone alag note karo. Posting ki removal date ko deadline mat samjho. Fees ya funding unclear hon toh pehle verify karo.',
        'List required documents and the exact closing date/timezone separately. A posting removal date is not an application deadline. Verify unclear fees or funding first.',
      ),
      (
        'Sirf ek doable action chuno, jaise CV ka ek relevant bullet tayyar karna. Apply status tab update karo jab tum khud submission verify kar lo.',
        'Choose one doable action, such as preparing one relevant CV bullet. Update Applied status only after you verify the submission yourself.',
      ),
    ];
    learn = (
      'Konsi requirement ka saboot hai aur konsi abhi unknown hai?',
      'Which requirement has supporting evidence, and which is still unknown?',
    );
  }
  return StepHelp(
    mission.steps[step],
    why,
    how[step],
    learn,
    step + 1 < mission.steps.length
        ? mission.steps[step + 1]
        : (
            'Apne notes aur nateeja review karo. Ye mission complete karna application, post ya PR submit hone ka saboot nahi.',
            'Review your notes and result. Completing this mission is not evidence that an application, post or PR was submitted.',
          ),
  );
}

const _growthWhy = <String, Words>{
  'readme': (
    'Khud instructions test karne se doosra shakhs project chala sakta hai.',
    'Testing the instructions helps another person run your project.',
  ),
  'contribution': (
    'Chhoti, tested change reviewer ko samajh aur verify karne mein asaan hoti hai.',
    'A small, tested change is easier for a reviewer to understand and verify.',
  ),
  'profile': (
    'Specific aur sachche examples tumhara current experience samjhate hain.',
    'Specific, truthful examples explain your current experience.',
  ),
  'post': (
    'Asal learning share karne se log tumhare kaam ko samajh sakte hain.',
    'Sharing a real lesson helps people understand your work.',
  ),
};
const _growthHow = <String, List<Words>>{
  'readme': [
    (
      'README se ek setup instruction chuno aur uski prerequisites note karo.',
      'Choose one setup instruction from the README and note its prerequisites.',
    ),
    (
      'Instruction khud try karo. Expected aur actual result likho, secret values hata kar.',
      'Try the instruction yourself. Record expected and actual results, removing secret values.',
    ),
    (
      'Sirf confusing instruction revise karo aur dobara test karo. Jo environment test nahi hua uska claim mat karo.',
      'Revise the confusing instruction and test again. Do not claim an environment you did not test.',
    ),
  ],
  'contribution': [
    (
      'Ek issue ki expected behavior aur contribution rules note karo. Scope ek chhoti change tak rakho.',
      'Note the expected behavior and contribution rules for one issue. Keep the scope to one small change.',
    ),
    (
      'Local branch par change karo. Asal test command aur pass/fail result record karo; test run nahi hua toh seedha likho.',
      'Make the change on a local branch. Record the actual test command and pass/fail result; say when a test was not run.',
    ),
    (
      'Diff mein credentials aur unrelated files check karo. PR draft mein problem, change aur test evidence do. Publish aur merge alag decisions hain.',
      'Check the diff for credentials and unrelated files. Include the problem, change and test evidence in the PR draft. Publishing and merging are separate decisions.',
    ),
  ],
  'profile': [
    (
      'Current education aur ek project mein apna role likho. Unverified experience ya skill add mat karo.',
      'Note your current education and role in one project. Do not add unverified experience or skills.',
    ),
    (
      'Headline mein current role aur focus rakho. About mein ek actual project ka problem aur tumhara contribution samjhao.',
      'Put your current role and focus in the headline. Explain one actual project problem and your contribution in About.',
    ),
    (
      'Har claim ke saamne evidence check karo. Public link khol kar dekho aur private contact details hatao.',
      'Check evidence for every claim. Open each public link and remove private contact details.',
    ),
  ],
  'post': [
    (
      'Ek completed milestone chuno. Tumhara kaam, team ka kaam aur abhi pending kaam alag note karo.',
      'Choose one completed milestone. Distinguish your contribution, team work and unfinished work.',
    ),
    (
      'Chaar chhote points likho: problem, apna action, observed result aur ek lesson. Invented numbers use mat karo.',
      'Write four short points: problem, your action, observed result and one lesson. Do not use invented numbers.',
    ),
    (
      'Facts, credits aur links verify karo. Draft sirf local hai; copy karna ya mission complete karna publish nahi karta.',
      'Verify facts, credits and links. This is only a local draft; copying or completing a mission does not publish it.',
    ),
  ],
};
