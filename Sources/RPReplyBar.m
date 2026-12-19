#import "RPReplyBar.h"
@interface RPReplyBar ()
@property(nonatomic,strong) UIButton *compact;
@property(nonatomic,strong) UIButton *style;
@property(nonatomic,strong) UILabel *title;
@property(nonatomic,strong) NSArray<UIButton *> *choices;
@property(nonatomic,strong) UIButton *refresh;
@property(nonatomic,strong) UIButton *settings;
@property(nonatomic,strong) UIButton *context;
@property(nonatomic,strong) UILabel *usage;
@property(nonatomic,strong) UILabel *footerHint;
@property(nonatomic,strong) UIView *stateCard;
@property(nonatomic,strong) UIImageView *stateIcon;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,strong) UILabel *stateTitle;
@property(nonatomic,strong) UILabel *stateDetail;
@property(nonatomic,strong) UIButton *unlock;
@property(nonatomic,copy) NSArray<NSString *> *replies;
@property(nonatomic) BOOL busy;
@property(nonatomic) BOOL keptAfterRefreshFailure;
@property(nonatomic) BOOL lacksTextComposer;
@end
@implementation RPReplyBar
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=UIColor.clearColor;
        self.compact=[UIButton buttonWithType:UIButtonTypeSystem];
        [self.compact setTitle:@"开启 AI 回复建议" forState:UIControlStateNormal]; self.compact.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        self.compact.tintColor=UIColor.systemTealColor;
        self.compact.backgroundColor=UIColor.tertiarySystemFillColor;
        self.compact.layer.cornerRadius=12;
        self.compact.contentEdgeInsets=UIEdgeInsetsMake(0,14,0,14);
        self.compact.accessibilityLabel=@"开启 AI 回复建议";
        [self.compact addTarget:self action:@selector(compactTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:self.compact];
        self.title=[UILabel new]; self.title.text=@"AI 回复建议"; self.title.font=[UIFont boldSystemFontOfSize:14]; self.title.textColor=UIColor.labelColor; [self addSubview:self.title];
        self.toggle=[UISwitch new]; self.toggle.onTintColor=UIColor.systemTealColor; self.toggle.transform=CGAffineTransformMakeScale(0.72,0.72); self.toggle.accessibilityLabel=@"帮我回复，开启自动建议";
        [self.toggle addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged]; [self addSubview:self.toggle];
        NSMutableArray *buttons=[NSMutableArray array];
        for (NSUInteger i=0;i<3;i++) {
            UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; b.tag=i;
            b.backgroundColor=UIColor.tertiarySystemGroupedBackgroundColor; b.layer.cornerRadius=12;
            b.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft; b.contentEdgeInsets=UIEdgeInsetsMake(8,12,8,12);
            b.titleLabel.font=[UIFont systemFontOfSize:13]; b.titleLabel.numberOfLines=2; b.titleLabel.lineBreakMode=NSLineBreakByTruncatingTail;
            [b setTitleColor:UIColor.labelColor forState:UIControlStateNormal]; [b addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside]; [b addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longChoice:)]]; [self addSubview:b]; [buttons addObject:b];
        } self.choices=buttons;
        self.footerHint=[UILabel new]; self.footerHint.text=@"点击填入 · 长按可发送"; self.footerHint.font=[UIFont systemFontOfSize:10]; self.footerHint.textColor=UIColor.secondaryLabelColor; [self addSubview:self.footerHint];
        self.usage=[UILabel new]; self.usage.font=[UIFont systemFontOfSize:10]; self.usage.textColor=UIColor.secondaryLabelColor; self.usage.textAlignment=NSTextAlignmentRight; self.usage.lineBreakMode=NSLineBreakByTruncatingTail; [self addSubview:self.usage];
        self.unlock=[self action:@"解锁畅聊" selector:@selector(unlockTapped)]; self.unlock.titleLabel.font=[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]; self.unlock.tintColor=UIColor.systemBlueColor; self.unlock.accessibilityLabel=@"配置自定义服务以解锁畅聊";
        self.style=[self action:@"自然" selector:@selector(styleTapped)];
        self.style.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        self.style.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;
        self.refresh=[self action:@"换一批" selector:@selector(refreshTapped)];
        self.refresh.contentHorizontalAlignment=UIControlContentHorizontalAlignmentRight;
        self.context=[self iconAction:@"text.bubble" label:@"上下文" selector:@selector(contextTapped)];
        self.settings=[self iconAction:@"gearshape" label:@"设置" selector:@selector(settingsTapped)];
        self.stateCard=[UIView new];
        self.stateCard.backgroundColor=UIColor.tertiarySystemGroupedBackgroundColor;
        self.stateCard.layer.cornerRadius=12;
        self.stateCard.isAccessibilityElement=YES;
        [self addSubview:self.stateCard];
        self.stateIcon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"bubble.left" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]]];
        self.stateIcon.tintColor=UIColor.systemTealColor;
        self.stateIcon.contentMode=UIViewContentModeCenter;
        [self.stateCard addSubview:self.stateIcon];
        self.spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        self.spinner.color=UIColor.systemTealColor;
        [self.stateCard addSubview:self.spinner];
        self.stateTitle=[UILabel new];
        self.stateTitle.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        self.stateTitle.textColor=UIColor.labelColor;
        [self.stateCard addSubview:self.stateTitle];
        self.stateDetail=[UILabel new];
        self.stateDetail.font=[UIFont systemFontOfSize:11];
        self.stateDetail.textColor=UIColor.secondaryLabelColor;
        self.stateDetail.numberOfLines=0;
        [self.stateCard addSubview:self.stateDetail];
        [self showReplies:@[] status:@"收到新消息后自动生成，也可以点换一批。" busy:NO];
    } return self;
}
- (UIButton *)action:(NSString *)title selector:(SEL)sel {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; [b setTitle:title forState:UIControlStateNormal]; b.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside]; [self addSubview:b]; return b;
}
- (UIButton *)iconAction:(NSString *)symbol label:(NSString *)label selector:(SEL)selector {
    UIButton *button=[self action:nil selector:selector];
    UIImageSymbolConfiguration *configuration=[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:configuration] forState:UIControlStateNormal];
    button.tintColor=UIColor.secondaryLabelColor;
    button.backgroundColor=UIColor.tertiarySystemFillColor;
    button.layer.cornerRadius=9;
    button.accessibilityLabel=label;
    return button;
}
- (void)setStyleName:(NSString *)name {
    [self.style setTitle:[name stringByAppendingString:@"  ▾"] forState:UIControlStateNormal];
    self.style.accessibilityLabel=@"回复风格";
    self.style.accessibilityValue=name;
    self.style.accessibilityHint=@"所选风格用于下一次生成";
}
- (void)setUsageText:(NSString *)text { self.usage.text=text; self.usage.accessibilityLabel=text; [self setNeedsLayout]; }
- (void)longChoice:(UILongPressGestureRecognizer *)gesture { if(gesture.state==UIGestureRecognizerStateBegan) { UIButton *b=(UIButton *)gesture.view; if(b.enabled && b.tag<(NSInteger)self.replies.count && self.onSend) self.onSend(self.replies[b.tag]); } }
- (void)compactTapped { if(self.onToggle) self.onToggle(YES); }
- (void)changed { if(self.onToggle) self.onToggle(self.toggle.on); [self setNeedsLayout]; }
- (void)styleTapped { if(self.onStyle) self.onStyle(); }
- (void)pick:(UIButton *)b { if(b.tag < (NSInteger)self.replies.count && self.onSelect) self.onSelect(self.replies[b.tag]); }
- (void)refreshTapped { if(self.onRefresh) self.onRefresh(); }
- (void)unlockTapped { if(self.onUnlock) self.onUnlock(); }
- (void)settingsTapped { if(self.onSettings) self.onSettings(); }
- (void)contextTapped { if(self.onContext) self.onContext(); }
- (CGFloat)stateCardHeightForWidth:(CGFloat)width {
    CGFloat textWidth=MAX(1,width-70);
    CGFloat detailHeight=ceil([self.stateDetail sizeThatFits:CGSizeMake(textWidth,CGFLOAT_MAX)].height);
    return MAX(62,29+detailHeight+10);
}
- (CGFloat)preferredHeightForWidth:(CGFloat)width {
    if (!self.toggle.on) return 64;
    CGFloat chrome = self.replies.count || self.usage.text.length ? 92 : 76;
    return chrome + (self.replies.count ? 50 * self.replies.count : [self stateCardHeightForWidth:width]+4);
}
- (void)showGenerationFailure:(NSString *)status {
    [self showReplies:@[] status:status busy:NO];
    self.stateTitle.text=@"生成失败";
    self.stateCard.accessibilityLabel=[NSString stringWithFormat:@"生成失败，%@",status ?: @""];
}
- (void)showReplies:(NSArray<NSString *> *)replies status:(NSString *)status busy:(BOOL)busy {
    self.keptAfterRefreshFailure=NO;
    self.replies=[replies subarrayWithRange:NSMakeRange(0,MIN(replies.count,self.choices.count))] ?: @[];
    self.busy=busy;
    self.stateTitle.text=busy ? @"正在生成回复" : @"暂无回复建议";
    self.stateDetail.text=status;
    self.stateCard.accessibilityLabel=[@[self.stateTitle.text,status ?: @""] componentsJoinedByString:@"，"];
    for (NSUInteger index=0; index<self.choices.count; index++) {
        UIButton *choice=self.choices[index];
        BOOL available=index<self.replies.count;
        [choice setTitle:available ? self.replies[index] : nil forState:UIControlStateNormal];
        choice.enabled=available && !busy;
    }
    self.refresh.enabled=!busy;
    [self.refresh setTitle:busy ? @"生成中…" : @"换一批" forState:UIControlStateNormal];
    self.style.enabled=!busy;
    [self setNeedsLayout];
}
- (void)showRefreshFailureKeepingReplies:(NSArray<NSString *> *)replies {
    [self showReplies:replies status:nil busy:NO];
    self.keptAfterRefreshFailure=YES;
}
- (void)setHasTextComposer:(BOOL)available {
    if (self.lacksTextComposer==!available) return;
    self.lacksTextComposer=!available;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w=self.bounds.size.width;
    BOOL expanded=self.toggle.on;
    CGFloat compactWidth=MIN(MAX(0,w-16),MAX(156,ceil(self.compact.intrinsicContentSize.width)));
    self.compact.hidden=expanded;
    self.compact.frame=CGRectMake((w-compactWidth)/2,10,compactWidth,44);
    self.toggle.hidden=self.title.hidden=self.refresh.hidden=self.context.hidden=self.settings.hidden=self.style.hidden=!expanded;
    BOOL showsUsage=expanded && self.usage.text.length>0;
    self.usage.hidden=self.unlock.hidden=!showsUsage;
    self.footerHint.hidden=!expanded || !self.replies.count;
    self.footerHint.text=self.keptAfterRefreshFailure ? @"换一批失败 · 已保留上批" :
        (self.lacksTextComposer ? @"切回键盘后可填入或发送" : @"点击填入 · 长按可发送");
    self.stateCard.hidden=!expanded || self.replies.count>0;
    self.stateIcon.hidden=self.busy;
    if (self.busy && !self.stateCard.hidden) [self.spinner startAnimating];
    else [self.spinner stopAnimating];
    CGFloat titleWidth=ceil(self.title.intrinsicContentSize.width);
    self.title.frame=CGRectMake(8,0,titleWidth,34);
    self.toggle.center=CGPointMake(CGRectGetMaxX(self.title.frame)+6+CGRectGetWidth(self.toggle.frame)/2,17);
    self.settings.frame=CGRectMake(w-38,2,30,30);
    self.context.frame=CGRectMake(w-74,2,30,30);
    self.style.frame=CGRectMake(8,35,MAX(0,w-108),28);
    self.refresh.frame=CGRectMake(w-92,35,84,28);
    for (NSUInteger index=0; index<self.choices.count; index++) {
        UIButton *choice=self.choices[index];
        choice.hidden=!expanded || index>=self.replies.count;
        choice.frame=CGRectMake(8,68+index*50,MAX(0,w-16),44);
        choice.accessibilityHint=self.lacksTextComposer ? @"切回键盘后可填入或发送" : @"点击填入输入框，长按可直接发送";
    }
    CGFloat cardHeight=[self stateCardHeightForWidth:w];
    self.stateCard.frame=CGRectMake(8,68,MAX(0,w-16),cardHeight);
    self.stateIcon.frame=CGRectMake(10,19,24,24);
    self.spinner.center=CGPointMake(22,31);
    CGFloat detailWidth=MAX(0,CGRectGetWidth(self.stateCard.bounds)-54);
    self.stateTitle.frame=CGRectMake(42,11,detailWidth,17);
    self.stateDetail.frame=CGRectMake(42,29,detailWidth,cardHeight-39);
    CGFloat footerY=[self preferredHeightForWidth:w]-26;
    self.footerHint.frame=CGRectMake(8,footerY+3,MAX(0,w-(showsUsage ? 166 : 16)),18);
    self.usage.frame=CGRectMake(w-158,footerY+3,82,18);
    self.unlock.frame=CGRectMake(w-72,footerY,68,24);
}
@end
